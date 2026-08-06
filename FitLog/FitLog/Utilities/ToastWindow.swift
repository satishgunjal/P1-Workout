import UIKit
import SwiftUI

/// A touch-passthrough overlay `UIWindow` for the app-wide error toast (Phase 3, CRUD-UX gate,
/// Build 3). Hosting the toast in its OWN window at `.alert` level makes it render ABOVE presented
/// `.sheet`/`.fullScreenCover`s (which live in the main window) — the root-ZStack host could not.
/// The window is transparent to touches: `hitTest` returns nil for the (non-interactive) toast
/// content, so every touch falls through to the app beneath.
final class PassthroughWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard let hit = super.hitTest(point, with: event) else { return nil }
        // The toast content is `allowsHitTesting(false)`, so any hit resolves to the hosting
        // controller's root view (the transparent background) → pass the touch through.
        return hit == rootViewController?.view ? nil : hit
    }
}

/// Owns the single passthrough toast window, attached to the active window scene. Created once,
/// idempotent, torn down if its scene disconnects (no leak).
@MainActor
final class ToastWindowManager {
    static let shared = ToastWindowManager()
    private init() {}

    private var window: PassthroughWindow?
    private var disconnectObserver: NSObjectProtocol?

    /// Install the overlay window on the active foreground scene, hosting the toast driven by
    /// `reporter`. Safe to call repeatedly (no-op once installed). Call from a view already in the
    /// scene (e.g. `ContentView.onAppear`) so a foreground-active `UIWindowScene` exists.
    func install(reporter: ErrorReporter) {
        guard window == nil else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        else { return }

        let w = PassthroughWindow(windowScene: scene)
        w.windowLevel = .alert                 // above the main window's sheets/fullScreenCovers + keyboard
        w.backgroundColor = .clear
        w.isOpaque = false
        let host = UIHostingController(rootView: ErrorToastHost(reporter: reporter, lock: AppLock.shared))
        host.view.backgroundColor = .clear
        w.rootViewController = host
        w.isHidden = false                     // shown but transparent + passthrough; content gated in the host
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
    }
}
