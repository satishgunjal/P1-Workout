import Foundation
import LocalAuthentication
import Observation
import SwiftUI

/// Abstraction over the biometric/passcode check so the lock state machine is unit-testable
/// (the real Face ID prompt is device-only). See `docs/features/app-lock.md`.
protocol BiometricAuthenticating: Sendable {
    /// True iff `.deviceOwnerAuthentication` can be evaluated — biometry OR a device passcode is
    /// enrolled. False means NO passcode is set: we must NOT enable the lock (would lock the user
    /// out, since `.deviceOwnerAuthentication` requires a passcode).
    func canEvaluate() -> Bool
    /// Present Face ID with automatic device-passcode fallback. Returns whether auth succeeded.
    func authenticate(reason: String) async -> Bool
}

/// Real implementation over `LAContext` with policy `.deviceOwnerAuthentication` (Face ID /
/// Touch ID, with automatic device-passcode fallback — the user can NEVER be locked out). A
/// fresh `LAContext` per call so no previously-evaluated context is reused.
struct LABiometricAuth: BiometricAuthenticating {
    /// `nonisolated` so constructing the default `auth` (`AppLock.init`'s `= LABiometricAuth()`
    /// default argument) is not a main-actor call in the nonisolated `static let shared = AppLock()`
    /// initializer context. The struct's methods keep their (protocol-inferred) isolation; only the
    /// initializer needs to be callable from a nonisolated context. Holds no state.
    nonisolated init() {}

    func canEvaluate() -> Bool {
        var error: NSError?
        return LAContext().canEvaluatePolicy(.deviceOwnerAuthentication, error: &error)
    }

    func authenticate(reason: String) async -> Bool {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { return false }
        return await withCheckedContinuation { continuation in
            context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { success, _ in
                continuation.resume(returning: success)
            }
        }
    }
}

/// Root controller for the opt-in Face ID app-lock (Phase 3, Build 2b).
///
/// - **Lock presentation (C1, 2026-08-07):** the lock + privacy cover render in an opaque `UIWindow`
///   (`LockWindowManager`) ABOVE the still-mounted app — NOT a `ContentView` replacement (the old
///   replacement unmounted the tab tree, the Issue-1 root cause). This state machine is UNCHANGED;
///   it just drives the window's show/hide via `isLocked`/`showPrivacyCover`.
/// - **Grace:** `backgroundedAt` is in-memory ONLY (never persisted); a cold launch starts nil,
///   so a kill-then-relaunch always locks. Return within `graceInterval` skips the re-lock.
/// - **Privacy cover:** DISTINCT from the lock — shown the instant the app is non-active so the
///   app-switcher snapshot leaks nothing, even during the grace window.
///
/// All decisions are LOCKED in `docs/features/app-lock.md`.
@MainActor
@Observable
final class AppLock {
    static let shared = AppLock()

    /// Return within this many seconds of backgrounding skips the lock. In-memory grace.
    nonisolated static let graceInterval: TimeInterval = 60

    /// Result of an auth-gated Settings toggle change.
    enum ToggleOutcome: Equatable { case enabled, disabled, refusedNoPasscode, authFailed, noChange }

    /// The app is gated behind the Lock screen (drives the replacement gate in `ContentView`).
    private(set) var isLocked: Bool
    /// The app-switcher privacy cover is shown (DISTINCT from `isLocked`).
    private(set) var showPrivacyCover: Bool = false

    /// When the app last went to background. IN-MEMORY ONLY — never persisted (a cold launch
    /// starts nil, so the grace never survives an app-kill; the app then always locks).
    private var backgroundedAt: Date?
    /// Suppresses the privacy cover while an in-app auth sheet is up — the Face ID prompt itself
    /// drives scenePhase to `.inactive`, and we don't want the cover to flash over Settings.
    private var isAuthenticating = false

    private let auth: BiometricAuthenticating
    /// Where the opt-in flag is read and written — a TEST SEAM ((ga)): unit tests run inside the app, so `.standard` is
    /// the app's own settings, and on a phone a test writing the flag there would switch the user's Face ID lock on or
    /// off. A test passes its own suite. Production passes nothing → `.standard`, the store Settings'
    /// `@AppStorage(UserDefaultsKeys.lockEnabled)` reads (AK1).
    private let defaults: UserDefaults

    init(auth: BiometricAuthenticating = LABiometricAuth(), defaults: UserDefaults = .standard) {
        self.auth = auth
        self.defaults = defaults
        // Cold launch ALWAYS locks when enabled (decisions 3–4).
        self.isLocked = Self.lockEnabledAtLaunch(defaults: defaults)
    }

    /// The persisted opt-in flag, honoring the DEBUG UITest force-off arg so the 24 UI smoke
    /// tests (which launch into the TabView) are never gated by a lock. The force-off exists only in DEBUG
    /// SIMULATOR builds (data safety, 2026-10-04): on a physical device the Face ID lock always applies.
    static func lockEnabledAtLaunch(defaults: UserDefaults) -> Bool {
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-uitestNoLock") { return false }
        #endif
        return defaults.bool(forKey: UserDefaultsKeys.lockEnabled)
    }

    /// Current opt-in state (read from UserDefaults; written only via `setEnabled`).
    var lockEnabled: Bool { defaults.bool(forKey: UserDefaultsKeys.lockEnabled) }

    // MARK: - Lifecycle (driven by the root scenePhase observer in ContentView)

    /// The root observer for the grace timestamp + privacy cover. Per-screen scenePhase handlers
    /// (ActiveWorkoutView / FinishWorkoutSheet) are UNTOUCHED — they handle only their own audio.
    func handleScenePhase(_ phase: ScenePhase, now: Date = Date()) {
        switch phase {
        case .active:
            showPrivacyCover = false
            if lockEnabled, let bg = backgroundedAt,
               Self.shouldLockOnForeground(backgroundedAt: bg, now: now) {
                isLocked = true
            }
            backgroundedAt = nil
        case .background:
            if !isAuthenticating { showPrivacyCover = true }
            if backgroundedAt == nil { backgroundedAt = now }   // start the grace clock once
        case .inactive:
            if !isAuthenticating { showPrivacyCover = true }
        @unknown default:
            break
        }
    }

    /// Pure grace decision (unit-testable, no state): elapsed ≥ grace → re-lock.
    nonisolated static func shouldLockOnForeground(
        backgroundedAt: Date, now: Date, grace: TimeInterval = graceInterval
    ) -> Bool {
        now.timeIntervalSince(backgroundedAt) >= grace
    }

    // MARK: - Unlock

    /// Attempt to unlock. On success → enter the app; on failure/cancel → STAY on the Lock
    /// screen (never fall through). Callers may re-invoke (the Unlock button re-prompts).
    func unlock() async {
        isAuthenticating = true
        defer { isAuthenticating = false }
        if await auth.authenticate(reason: AppLockCopy.unlockReason) {
            isLocked = false
        }
    }

    // MARK: - Settings toggle (auth-gated enable/disable)

    /// Enable/disable the lock. Enabling requires a passcode/biometry to be enrolled AND one
    /// successful auth (proves the user can pass it). Disabling requires a successful auth (so a
    /// briefly-unlocked phone can't be silently un-locked). No change → `.noChange`.
    func setEnabled(_ desired: Bool) async -> ToggleOutcome {
        guard desired != lockEnabled else { return .noChange }
        isAuthenticating = true
        defer { isAuthenticating = false }
        if desired {
            guard auth.canEvaluate() else { return .refusedNoPasscode }
            guard await auth.authenticate(reason: "Enable App Lock") else { return .authFailed }
            defaults.set(true, forKey: UserDefaultsKeys.lockEnabled)
            return .enabled
        } else {
            guard await auth.authenticate(reason: "Disable App Lock") else { return .authFailed }
            defaults.set(false, forKey: UserDefaultsKeys.lockEnabled)
            return .disabled
        }
    }
}
