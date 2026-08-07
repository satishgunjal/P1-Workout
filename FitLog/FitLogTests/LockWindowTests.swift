import XCTest
@testable import FitLog

/// C1: the pure precedence behind the lock window's show/hide + content selection. Foreground-locked
/// wins over the cover; neither → `.none` (window hidden). The AppLock state machine itself is
/// covered by `AppLockTests` (unchanged); this only pins the window-driving mapping.
final class LockWindowTests: XCTestCase {

    func testContent_lockedShowsLock_evenIfCoverAlsoSet() {
        XCTAssertEqual(LockWindowManager.content(isLocked: true, showPrivacyCover: false), .lock)
        // Precedence: a foreground re-lock during grace can have both flags true briefly → lock wins.
        XCTAssertEqual(LockWindowManager.content(isLocked: true, showPrivacyCover: true), .lock)
    }

    func testContent_coverWhenNotLocked() {
        XCTAssertEqual(LockWindowManager.content(isLocked: false, showPrivacyCover: true), .cover)
    }

    func testContent_noneWhenNeither() {
        // The window must HIDE here — an opaque window left visible with no content would blank the app.
        XCTAssertEqual(LockWindowManager.content(isLocked: false, showPrivacyCover: false), .none)
    }
}
