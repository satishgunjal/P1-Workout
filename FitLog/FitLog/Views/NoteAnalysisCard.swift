import SwiftUI
import SwiftData

/// The note-analysis card (Phase 5.1 Build G), pinned at the BOTTOM of the Analytics tab, directly
/// below the simple note↔performance pairing (metric #5, which is unchanged — LOCKED #3). It is the
/// agent-layer's first user-facing surface: on-demand AI analysis of whether the user's session notes
/// matched their measured performance.
///
/// ON-DEMAND ONLY — nothing runs until Run is tapped. First run asks for the `workout` consent scope in
/// plain words; declining makes no call. Streamed text appears as it arrives (LOCKED #2). Tokens/cost
/// are not shown in this build.
struct NoteAnalysisCard: View {
    @StateObject private var model: NoteAnalysisModel

    init(context: ModelContext) {
        _model = StateObject(wrappedValue: NoteAnalysisComposition.makeModel(context: context))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch model.phase {
            case .idle:            runPrompt(subtitle: "Check whether your notes matched how you actually performed.")
            case .consentPrompt:   consentPrompt
            case .running:         runningView
            case .completed:       answerView(title: nil)
            case .degraded:        answerView(title: model.reason ?? "Partial answer.")
            case .failed:          failedView
            case .cancelled:       cancelledView
            case .consentDeclined: declinedView
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
    }

    // MARK: - Idle / re-run prompt

    private func runPrompt(subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            runButton(title: "Analyze my notes")
        }
    }

    private func runButton(title: String) -> some View {
        Button {
            model.runTapped()
        } label: {
            Label(title, systemImage: "sparkles")
                .fontWeight(.semibold)
        }
        .buttonStyle(.borderedProminent)
        .accessibilityIdentifier("analyzeNotesButton")
    }

    // MARK: - Consent prompt (first run) — plain wording about what leaves the device

    private var consentPrompt: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Send workout data to AI?", systemImage: "lock.shield")
                .font(.headline)
            Text("To analyze your notes, FitLog sends your workout data — the sets, notes, and dates you have logged — to the OpenAI API. Nothing is sent until you allow it.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            HStack {
                Button("Allow") { model.grantConsentAndRun() }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("consentAllowButton")
                Button("Not now") { model.declineConsent() }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("consentDeclineButton")
            }
        }
    }

    // MARK: - Running (streaming + cancel)

    private var runningView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ProgressView()
                Text("Analyzing your last 3 months…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if !model.text.isEmpty {
                Text(model.text)
                    .font(.subheadline)
                    .textSelection(.enabled)
            }
            Button("Cancel", role: .cancel) { model.cancel() }
                .buttonStyle(.bordered)
                .accessibilityIdentifier("cancelAnalysisButton")
        }
        .accessibilityIdentifier("noteAnalysisRunning")
    }

    // MARK: - Completed / degraded (answer text, optional reason line)

    private func answerView(title: String?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            Text(model.text)
                .font(.subheadline)
                .textSelection(.enabled)
                .accessibilityIdentifier("noteAnalysisAnswer")
            runButton(title: "Analyze again")
        }
    }

    // MARK: - Failed

    private var failedView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(model.reason ?? "Something went wrong. Please try again.", systemImage: "exclamationmark.triangle")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("noteAnalysisError")
            runButton(title: "Try again")
        }
    }

    // MARK: - Cancelled

    private var cancelledView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Analysis cancelled.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if !model.text.isEmpty {
                Text(model.text)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            runButton(title: "Analyze my notes")
        }
    }

    // MARK: - Consent declined

    private var declinedView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Analysis needs your OK to send workout data. You can allow it any time.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("noteAnalysisDeclined")
            runButton(title: "Analyze my notes")
        }
    }
}
