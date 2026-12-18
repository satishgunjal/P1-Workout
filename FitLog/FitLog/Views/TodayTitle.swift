import SwiftUI

/// Today's title, drawn by the app in the page: "Priority One Workout" (`AppName.full`) when it fits on one line at the
/// user's text size, "P1 Workout" (`AppName.short`) when it does not.
///
/// WHY the app draws it: the system large title cannot change its words when they do not fit — it cuts them ("…").
/// Here the measured width chooses (`ViewThatFits`), never a list of text sizes or phones; each name is one line that
/// never wraps, cuts or shrinks. The accessibility identifier "FitLog" — the inside name, never shown or read out —
/// keeps the UI tests' `staticTexts["FitLog"]` waits for Today working, whichever name is shown; only the chosen text
/// is in the tree, so Today has exactly one element with it.
struct TodayTitle: View {
    var body: some View {
        ViewThatFits(in: .horizontal) {
            line(AppName.full)
            line(AppName.short)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// One name on one line, in the look of the system large title, read by VoiceOver as a heading with its own words.
    private func line(_ name: String) -> some View {
        Text(name)
            .font(.largeTitle)
            .fontWeight(.bold)
            .foregroundStyle(.primary)
            .lineLimit(1)
            .fixedSize(horizontal: true, vertical: false)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("FitLog")
    }
}
