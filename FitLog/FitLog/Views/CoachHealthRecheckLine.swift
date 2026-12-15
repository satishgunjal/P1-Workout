import SwiftUI

/// The re-read line under a settled Coach answer (feature "coach-health-readiness", decisions 24–29; coach.md "The
/// thread"): the exchange's `CoachModel.HealthRecheck.line`, rendered verbatim — "Checking Apple Health again…" while
/// Coach reads Apple Health again, then "Checked again at {time} — nothing changed". The words are the model's
/// (`CoachModel.healthRecheckingLine`, `healthNothingChangedLine(time:)`); this view holds no logic.
struct CoachHealthRecheckLine: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("coachHealthRecheckLine")
    }
}
