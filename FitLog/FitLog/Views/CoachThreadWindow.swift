import CoreGraphics

/// WHICH SETTLED EXCHANGES COACH BUILDS (docs/features/coach.md "The thread"): the newest 20 when it opens, and the 20
/// before the first built one each time the user arrives at the top of the list. A pure value — `CoachView` holds one
/// per opening, tells it every move of the list, and `CoachSettledList` lists what `built(of:)` gives.
///
/// It is NOT "the last 20": the FIRST built position is fixed when Coach opens and moves only at an arrival, so an
/// exchange that settles while Coach is open joins at the end and none leaves.
///
/// `nonisolated`: pure value logic, like `CoachScrollFollow` (the module's default isolation is the main actor).
nonisolated struct CoachThreadWindow: Equatable {
    /// How many exchanges are built when Coach opens, and how many more at each arrival at the top.
    static let batch = 20

    /// How far below the top of the content the visible part may begin, in points, and still count as "at the top".
    static let atTheTopDistance: CGFloat = 300

    /// The position in the thread of the first built exchange; nil until Coach has appeared.
    private var firstBuilt: Int?

    /// The list has been more than `atTheTopDistance` from the top since the last arrival. False at first: the first
    /// layout stands at the top, before Coach has moved to its end, and that is no arrival.
    private var hasBeenAway = false

    /// Coach opened on a thread of `count` exchanges. Only the first call counts: what the user has brought in since
    /// stays built.
    mutating func opened(count: Int) {
        guard firstBuilt == nil else { return }
        firstBuilt = Self.startOfNewest(in: count)
    }

    /// The list moved — whoever moved it — so that the visible part begins `distanceFromTop` points below the top of the
    /// content. An ARRIVAL is the change from more than `atTheTopDistance` to that or less. Returns whether earlier
    /// exchanges were added for it.
    mutating func listMoved(distanceFromTop: CGFloat) -> Bool {
        guard distanceFromTop <= Self.atTheTopDistance else {
            hasBeenAway = true
            return false
        }
        guard hasBeenAway else { return false }
        hasBeenAway = false
        return arrivedAtTop()
    }

    /// One arrival: the exchanges before the first built one are added, `batch` of them or as many as remain. Returns
    /// whether there were any.
    @discardableResult
    mutating func arrivedAtTop() -> Bool {
        guard let first = firstBuilt, first > 0 else { return false }
        firstBuilt = max(0, first - Self.batch)
        return true
    }

    /// The built part of `thread`, in its order. Never fewer than the newest `batch` the thread has, so a thread that
    /// became shorter than the first built position still shows its newest ones.
    func built<Element>(of thread: [Element]) -> ArraySlice<Element> {
        let newest = Self.startOfNewest(in: thread.count)
        return thread[min(firstBuilt ?? newest, newest)...]
    }

    private static func startOfNewest(in count: Int) -> Int { max(0, count - batch) }
}
