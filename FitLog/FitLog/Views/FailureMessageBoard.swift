import Accessibility
import Foundation
import Observation
import SwiftUI

/// What the failure-message window shows, says and takes a touch on (docs/features/settings-export.md SE1): which of the
/// reporter's held texts are visible now, the VoiceOver announcement of each, and where each message stands on screen.
/// `ErrorToastHost` draws it; `PassthroughWindow` asks it about a touch.
@MainActor
@Observable
final class FailureMessageBoard {
    /// At most this many messages show at once; a further one waits until one of them goes.
    static let maxVisible = 3

    let reporter: ErrorReporter
    private let lock: AppLock
    /// Tells VoiceOver one text. A test passes its own.
    @ObservationIgnored private let announce: (String) -> Void
    /// What `visible` was at the last `announceNewlyVisible()`.
    @ObservationIgnored private var lastVisible: [String] = []
    /// Each message's last reported frame, in window coordinates. Not observed, so a new frame re-renders nothing. A text
    /// that left keeps its old frame here; `holdsMessage(at:)` reads only the visible ones.
    @ObservationIgnored private(set) var frames: [String: CGRect] = [:]

    /// `announce` nil = the real VoiceOver announcement.
    init(reporter: ErrorReporter, lock: AppLock, announce: ((String) -> Void)? = nil) {
        self.reporter = reporter
        self.lock = lock
        self.announce = announce ?? { AccessibilityNotification.Announcement($0).post() }
    }

    /// The messages on screen, top to bottom: none while the app is locked or behind the privacy cover (they stay held
    /// and show on return), else the first three held, oldest first.
    var visible: [String] {
        if lock.isLocked || lock.showPrivacyCover { return [] }
        return Array(reporter.messages.prefix(Self.maxVisible))
    }

    /// Announces each text that is visible now and was not at the last call, once, with its exact text. The host calls it
    /// whenever `visible` changed — so a text raised while hidden is announced when it shows, and one that was covered is
    /// announced again on return.
    func announceNewlyVisible() {
        let now = visible
        let before = lastVisible
        lastVisible = now
        for text in now where !before.contains(text) { announce(text) }
    }

    /// The host reports where the message `text` stands, in window coordinates.
    func setFrame(_ frame: CGRect, of text: String) {
        frames[text] = frame
    }

    /// True only for a point on a message that is visible NOW.
    func holdsMessage(at point: CGPoint) -> Bool {
        visible.contains { frames[$0]?.contains(point) ?? false }
    }
}
