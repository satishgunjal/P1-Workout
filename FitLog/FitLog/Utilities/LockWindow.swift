import UIKit
import SwiftUI

/// Opaque, touch-CAPTURING overlay `UIWindow` that hosts the Face ID lock screen AND the
/// app-switcher privacy cover (C1, 2026-08-07). The INVERSE of the CRUD toast's `PassthroughWindow`:
/// it must cover everything, be fully opaque, and intercept every touch. It reuses
/// `ToastWindowManager`'s scaffolding (scene lookup, `UIHostingController` root, scene-disconnect
/// teardown) but sits at a level ABOVE the toast.
///
/// WHY a window (superseding the old ContentView replacement gate): rendering `LockScreenView`
/// INSTEAD of the TabView unmounted the tab tree, destroying the active-workout `fullScreenCover`
/// and the logger's transient selection — the two Issue-1 bugs (unlock landed on Today+Resume; the
/// in-progress variation reverted). A window sits ABOVE the still-mounted tree, so unlock merely
/// removes it — nothing remounts, nothing is lost. It also covers presented sheets/covers (which the
/// old in-tree ZStack privacy cover could not), which is what lets the app-switcher snapshot stay
/// covered even with a modal open. Plain `UIWindow` (default `hitTest`) → it captures all touches.
@MainActor
final class LockWindowManager {
    static let shared = LockWindowManager()
    private init() {}

    /// What the lock window shows for a given `AppLock` state — pure + precedence-defining:
    /// foreground-locked wins over the cover; neither → `.none` (the window HIDES, since an opaque
    /// window left visible with no content would blank the app). `nonisolated` so it is trivially
    /// unit-testable. Unit-tested in `LockWindowTests`.
    enum Content: Equatable { case lock, cover, none }
    nonisolated static func content(isLocked: Bool, showPrivacyCover: Bool) -> Content {
        if isLocked { return .lock }
        if showPrivacyCover { return .cover }
        return .none
    }

    private var window: UIWindow?
    private var lock: AppLock?
    private var disconnectObserver: NSObjectProtocol?

    /// Install the opaque lock window on the active scene, hosting content driven by `lock`.
    /// Idempotent; safe to call repeatedly (updates the `lock` ref + refreshes). Call from a view
    /// already in the scene (`ContentView.onAppear`) so a foreground-active `UIWindowScene` exists.
    func install(lock: AppLock) {
        self.lock = lock
        guard window == nil else { refresh(); return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        else { return }

        let w = UIWindow(windowScene: scene)   // plain UIWindow → default hitTest CAPTURES touches
        // Strictly above the toast (`.alert`) so the lock covers the app, presented sheets/covers,
        // AND the toast window.
        w.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.alert.rawValue + 1)
        w.backgroundColor = .systemBackground
        w.isOpaque = true
        let host = UIHostingController(rootView: LockWindowRoot(lock: lock))
        w.rootViewController = host
        w.isHidden = true                      // start hidden; refresh() shows it when state warrants
        window = w

        disconnectObserver = NotificationCenter.default.addObserver(
            forName: UIScene.didDisconnectNotification, object: scene, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.window?.isHidden = true
                self.window = nil
                if let obs = self.disconnectObserver {
                    NotificationCenter.default.removeObserver(obs)
                    self.disconnectObserver = nil
                }
            }
        }
        refresh()
    }

    /// Show/hide the window to match the current `AppLock` state. The hosted SwiftUI root swaps
    /// lock↔cover on its own (it observes `lock`); this only toggles VISIBILITY, because an opaque
    /// window must be HIDDEN when there is nothing to show (else it blanks the live app beneath).
    func refresh() {
        guard let window, let lock else { return }
        let shouldShow = Self.content(isLocked: lock.isLocked, showPrivacyCover: lock.showPrivacyCover) != .none
        window.isHidden = !shouldShow
    }
}

/// The lock window's SwiftUI root. Observes `AppLock` (via a plain `let` — `@Observable` re-renders
/// the view when a read property changes) and renders the lock screen, the privacy cover, or a
/// placeholder — matching `LockWindowManager.content`'s precedence. `LockScreenView`'s auto-prompt
/// `.task` fires when the lock content appears, exactly as before.
private struct LockWindowRoot: View {
    let lock: AppLock
    var body: some View {
        switch LockWindowManager.content(isLocked: lock.isLocked, showPrivacyCover: lock.showPrivacyCover) {
        case .lock:  LockScreenView(lock: lock)
        case .cover: PrivacyCoverView()
        case .none:  Color(.systemBackground)   // window is hidden in this state (refresh())
        }
    }
}
