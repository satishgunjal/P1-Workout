import UIKit
import SwiftUI

/// The overlay `UIWindow` of the app-wide failure messages (docs/features/settings-export.md SE1). Hosting them in their
/// OWN window at `.alert` level makes them render ABOVE presented `.sheet`/`.fullScreenCover`s (which live in the main
/// window). It takes a touch ONLY on a message: everywhere else `hitTest` returns nil, so the touch falls through to the
/// app beneath.
final class PassthroughWindow: UIWindow {
    /// Whether a point of the window lies on a visible message (`FailureMessageBoard.holdsMessage(at:)`).
    var holdsMessage: @MainActor (CGPoint) -> Bool = { _ in false }

    /// Decided by the messages' own frames, never by comparing the hit view with the root view: the hosting view can
    /// itself be the hit view for SwiftUI content.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard holdsMessage(point) else { return nil }
        return super.hitTest(point, with: event)
    }

    /// A tap on a message never takes the keyboard away from the app.
    override var canBecomeKey: Bool { false }
}

/// Owns the single failure-message window, attached to the active window scene. Created once,
/// idempotent, torn down if its scene disconnects (no leak).
@MainActor
final class ToastWindowManager {
    static let shared = ToastWindowManager()
    private init() {}

    private var window: PassthroughWindow?
    private var disconnectObserver: NSObjectProtocol?

    /// Install the overlay window on the active foreground scene, hosting the messages `reporter` holds.
    /// Safe to call repeatedly (no-op once installed). Call from a view already in the
    /// scene (e.g. `ContentView.onAppear`) so a foreground-active `UIWindowScene` exists.
    func install(reporter: ErrorReporter) {
        guard window == nil else { return }
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        guard let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        else { return }

        let w = Self.makeWindow(scene: scene, board: FailureMessageBoard(reporter: reporter, lock: AppLock.shared))
        w.isHidden = false                     // shown but transparent; what it draws is gated in the board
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

    /// The configured window for `board` on `scene`, not yet shown. Also called by the unit tests, with a board of their own.
    static func makeWindow(scene: UIWindowScene, board: FailureMessageBoard) -> PassthroughWindow {
        let w = PassthroughWindow(windowScene: scene)
        w.windowLevel = .alert                 // above the main window's sheets/fullScreenCovers + keyboard
        w.backgroundColor = .clear
        w.isOpaque = false
        w.holdsMessage = { board.holdsMessage(at: $0) }
        let host = UIHostingController(rootView: ErrorToastHost(board: board))
        host.view.backgroundColor = .clear
        w.rootViewController = host
        return w
    }
}
