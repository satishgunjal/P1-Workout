import SwiftUI

/// Reports every move of Coach's list as the distance from the conversation's end to the list's lower edge, and by whom
/// it was made: the user (`tracking`, `interacting`, `decelerating`) or the app (`animating`, `idle`). It decides
/// nothing — the rule is `CoachScrollFollow`.
///
/// A change of the content's height alone (a streamed piece arriving) is no move, also with a finger on the screen: only
/// a changed offset is reported. When a user's scroll comes to rest its final distance is reported once more, because
/// its last step can arrive after the phase has already changed.
struct CoachScrollReports: ViewModifier {
    let byUser: (CGFloat) -> Void
    let byApp: (CGFloat) -> Void

    /// Who has the list now. A plain class, not observed: writing it while the user scrolls redraws nothing.
    private final class Hand {
        var isOnList = false
        /// The list moved since the finger came down. A tap moves nothing, so it ends no scroll.
        var moved = false
    }
    @State private var hand = Hand()

    func body(content: Content) -> some View {
        content
            .onScrollPhaseChange { old, new, context in
                if Self.isUser(new) {
                    if !Self.isUser(old) { hand.moved = false }
                    hand.isOnList = true
                } else {
                    hand.isOnList = false
                    // Only at rest: a scroll the app took over (`animating`) has no final distance of the user's.
                    if Self.isUser(old), new == .idle, hand.moved {
                        byUser(CoachScrollReading(context.geometry).distanceFromEnd)
                    }
                }
            }
            .onScrollGeometryChange(for: CoachScrollReading.self) { CoachScrollReading($0) } action: { old, new in
                guard new.offset != old.offset else { return }
                if hand.isOnList {
                    hand.moved = true
                    byUser(new.distanceFromEnd)
                } else {
                    byApp(new.distanceFromEnd)
                }
            }
    }

    private static func isUser(_ phase: ScrollPhase) -> Bool {
        phase == .tracking || phase == .interacting || phase == .decelerating
    }
}

/// What `CoachScrollReports` reads of the list's geometry.
nonisolated struct CoachScrollReading: Equatable {
    let offset: CGFloat
    /// From the lower edge of the visible part to the end of the content, never below 0 (the bounce at the end).
    let distanceFromEnd: CGFloat

    init(_ geometry: ScrollGeometry) {
        offset = geometry.contentOffset.y
        distanceFromEnd = max(0, geometry.contentSize.height - geometry.visibleRect.maxY)
    }
}
