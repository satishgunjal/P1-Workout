import SwiftUI

/// Reports every move of Coach's list as the distance from the top of the content to the visible part, and KEEPS THE
/// PLACE when earlier exchanges appear above it: the list then moves by exactly the height the content gained, so the
/// exchange the user is reading stays where it is on screen. When earlier ones are added is not decided here — the rule
/// is `CoachThreadWindow`.
///
/// The scroll position is this modifier's own state, so a place kept does not run `CoachView`'s body for it.
struct CoachEarlierExchanges: ViewModifier {
    /// The list moved. Returns whether earlier exchanges are added for it: then, and only then, the next growth of the
    /// content is theirs.
    let onMove: (_ distanceFromTop: CGFloat) -> Bool

    /// Whether added exchanges have not been laid out yet. A plain class, not observed: writing it redraws nothing.
    private final class Wait {
        var isOn = false
    }
    @State private var wait = Wait()
    @State private var position = ScrollPosition(idType: Never.self)

    func body(content: Content) -> some View {
        content
            .scrollPosition($position)
            .onScrollGeometryChange(for: CoachTopReading.self) { CoachTopReading($0) } action: { old, new in
                if wait.isOn, new.contentHeight > old.contentHeight {
                    wait.isOn = false
                    keepPlace(from: old, to: new)
                }
                if onMove(new.distanceFromTop) { wait.isOn = true }
            }
    }

    /// The content grew above the visible part. Not animated, and a glide goes on. `new` already holds what the finger or
    /// the glide moved in the same moment, so only the growth is added to it.
    private func keepPlace(from old: CoachTopReading, to new: CoachTopReading) {
        let growth = new.contentHeight - old.contentHeight
        // The system moved the list by the growth itself: a finger or a glide toward the top never moves it DOWN by more
        // than half of it.
        guard new.distanceFromTop - old.distanceFromTop < growth / 2 else { return }
        var transaction = Transaction(animation: nil)
        transaction.scrollPositionUpdatePreservesVelocity = true
        withTransaction(transaction) {
            position.scrollTo(y: new.distanceFromTop + growth)
        }
    }
}

/// What `CoachEarlierExchanges` reads of the list's geometry.
nonisolated struct CoachTopReading: Equatable {
    /// From the top of the content to the top of the visible part, 0 when the list stands at its top (negative in the
    /// bounce). The raw offset counts from under the navigation bar, where it is MINUS the top inset at the top of the
    /// list; `ScrollPosition.scrollTo(y:)` counts from the content's top below the bar. With the inset added both count
    /// from the same place.
    let distanceFromTop: CGFloat
    let contentHeight: CGFloat

    init(_ geometry: ScrollGeometry) {
        distanceFromTop = geometry.contentOffset.y + geometry.contentInsets.top
        contentHeight = geometry.contentSize.height
    }
}
