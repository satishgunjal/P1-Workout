import SwiftUI

/// The Health data card under a settled Coach answer (feature "coach-health-readiness", decisions 19–21; coach.md
/// "The Health data card"). Drawn from the exchange's `CoachModel.HealthCard` state; the actions are the model's
/// (`allowHealthTapped`, `declineHealthTapped`), handed in so this view holds no logic.
///
/// - **Pending** — one card in the confirmation card's style: "Send Health data to AI?", the sentence for the provider
///   chosen when the card is drawn (`AgentConsentPrompt.healthSentence(for:)`, read as the workout prompt reads it),
///   then **Not now** and **Allow**.
/// - **Allowed** — "Health data allowed", in the confirmed line's style.
/// - **Declined** — "Coach can't read your Health data. You can allow it any time.", a footnote in the secondary colour.
struct CoachHealthCard: View {
    let state: CoachModel.HealthCard
    let onNotNow: () -> Void
    let onAllow: () -> Void

    var body: some View {
        switch state {
        case .pending:  card
        case .allowed:  allowedLine
        case .declined: declinedLine
        }
    }

    private var card: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "heart.text.square")
                    .foregroundStyle(Color.accentColor)
                Text(CoachModel.healthCardTitle)
                    .font(.subheadline.weight(.semibold))
                    .accessibilityIdentifier("coachHealthCardTitle")
            }
            Text(AgentConsentPrompt.healthSentence(for: AIProviderChoiceSource.live.provider))
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("coachHealthCardSentence")
            HStack(spacing: 12) {
                Button("Not now", action: onNotNow)
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("coachHealthNotNow")
                Button("Allow", action: onAllow)
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("coachHealthAllow")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
        // No identifier on this CONTAINER: a container's id propagates to its children and shadows theirs (the
        // Build 9b lesson). The title, the sentence and the buttons carry the identifiers.
    }

    private var allowedLine: some View {
        Label(CoachModel.healthAllowedLine, systemImage: "checkmark.circle.fill")
            .font(.footnote)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("coachHealthAllowedLine")
    }

    private var declinedLine: some View {
        Text(CoachModel.healthDeclinedLine)
            .font(.footnote)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier("coachHealthDeclinedLine")
    }
}
