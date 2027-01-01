import SwiftUI

/// Counts how often named places of the app ran, for the UI tests that prove a screen is NOT drawn again (launch argument
/// `-uitestRedrawProbe`; docs/features/coach.md "UI-test plumbing"). The counts are plain memory that no view observes,
/// so counting never causes a redraw.
///
/// SIMULATOR-ONLY, like every `-uitest…` argument (data safety, 2026-10-04): on a device and in a Release build
/// `count(_:)` is an empty function and the element below does not exist, so callers need no `#if`.
enum RedrawProbe {
    /// The places, in the order the element lists them. All six are counted: a settled row's body, Today's body, and the
    /// body of each tab's root (`Views/TabRoot….swift`), which creates that tab's screen.
    enum Place: String, CaseIterable {
        case coachSettledRow, todayBody, todayRoot, historyRoot, progressRoot, statsRoot
    }

    #if DEBUG && targetEnvironment(simulator)
    static let isOn = ProcessInfo.processInfo.arguments.contains("-uitestRedrawProbe")
    private static var counts: [Place: Int] = [:]

    /// Call once per run of a body: `let _ = RedrawProbe.count(.place)`. Does nothing without the launch argument.
    static func count(_ place: Place) {
        guard isOn else { return }
        counts[place, default: 0] += 1
    }

    /// The counts as the element gives them: `name=number` in the order of `Place`, separated by single spaces.
    static var reading: String {
        Place.allCases.map { "\($0.rawValue)=\(counts[$0, default: 0])" }.joined(separator: " ")
    }
    #else
    static func count(_ place: Place) {}
    #endif
}

extension View {
    /// Puts the probe's element over this screen's top corner — only under the launch argument; otherwise, and in every
    /// other build, the content is given back unchanged.
    @ViewBuilder func redrawProbeElement() -> some View {
        #if DEBUG && targetEnvironment(simulator)
        if RedrawProbe.isOn {
            overlay(alignment: .topLeading) { RedrawProbeElement() }
        } else {
            self
        }
        #else
        self
        #endif
    }
}

#if DEBUG && targetEnvironment(simulator)
/// One clear 1×1 point accessibility element, `redrawProbe`, whose VALUE is the counts. An overlay, so it takes no room;
/// it takes no touch; and it refreshes ITSELF twice a second, so reading the counts makes no other view update.
private struct RedrawProbeElement: View {
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.5)) { _ in
            Color.clear
                .frame(width: 1, height: 1)
                .accessibilityElement()
                .accessibilityIdentifier("redrawProbe")
                .accessibilityValue(RedrawProbe.reading)
        }
        .allowsHitTesting(false)
    }
}
#endif
