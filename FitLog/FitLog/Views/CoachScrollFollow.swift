import CoreGraphics

/// THE FOLLOW RULE of Coach's conversation (docs/features/coach.md "The thread"): whether the screen keeps the newest
/// text in view. A pure value — `CoachView` holds one per opening and sends it every scroll report, the user's and the
/// app's own, so which of them counts is decided here and not in the view.
///
/// `nonisolated`: pure value logic, like `MarkdownRendering` (the module's default isolation is the main actor).
nonisolated struct CoachScrollFollow: Equatable {
    /// How far below the list's lower edge the end of the conversation may lie, in points, and still count as "at the
    /// bottom" after the user scrolled.
    static let atTheEndDistance: CGFloat = 40

    /// Whether Coach follows the newest text. It does when Coach opens.
    private(set) var follows = true

    /// The USER scrolled the list, so that the conversation's end lies `distanceFromEnd` points below its lower edge.
    mutating func userScrolled(distanceFromEnd: CGFloat) {
        follows = distanceFromEnd <= Self.atTheEndDistance
    }

    /// A move the APP made itself. It changes nothing, whatever the distance: the app's own scroll passes through every
    /// distance on its way, and none of them says what the user wants to read.
    mutating func appScrolled(distanceFromEnd: CGFloat) {}

    /// The user sent a question: they want its answer, wherever they had scrolled to.
    mutating func userSentQuestion() {
        follows = true
    }
}
