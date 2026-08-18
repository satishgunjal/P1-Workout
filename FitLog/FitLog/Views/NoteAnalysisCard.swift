import SwiftUI
import SwiftData

/// The note-analysis card (Phase 5.1 Build G; scoped in Build J), pinned at the BOTTOM of the Analytics
/// tab, directly below the simple note↔performance pairing (metric #5, unchanged — LOCKED #3). It is the
/// agent-layer's first user-facing surface: on-demand AI analysis of whether the user's notes matched
/// their measured performance, for ONE exercise the user picks.
///
/// ON-DEMAND ONLY — nothing runs until Run is tapped, and only after an exercise is picked (NO default).
/// First run asks for the `workout` consent scope; declining makes no call. Streamed text appears as it
/// arrives (LOCKED #2), shown PLAIN while streaming; the settled answer is rendered as markdown
/// (headings/bold/lists). Tokens/cost are not shown.
struct NoteAnalysisCard: View {
    @StateObject private var model: NoteAnalysisModel

    init(context: ModelContext) {
        _model = StateObject(wrappedValue: NoteAnalysisComposition.makeModel(context: context))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            switch model.phase {
            case .idle:            runPrompt(subtitle: "Pick an exercise to check whether your notes matched how you performed.")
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

    // MARK: - Start controls (exercise picker + run button)

    /// The picker (no default) + run button. Shown in every state that can start a run. If the user has
    /// logged nothing, there is nothing to analyse.
    @ViewBuilder
    private func startControls(runTitle: String) -> some View {
        if model.exercises.isEmpty {
            Text("Log a workout first, then you can analyze it here.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        } else {
            HStack {
                Text("Exercise").font(.subheadline)
                Spacer()
                Picker("", selection: $model.selectedExerciseID) {
                    Text("Choose an exercise").tag(String?.none)
                    ForEach(model.exercises) { ex in
                        Text(ex.name).tag(String?.some(ex.id))
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .accessibilityIdentifier("exercisePicker")
            }
            runButton(title: runTitle)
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
        .disabled(!model.canRun)                 // stays disabled until an exercise is picked (no default)
        .accessibilityIdentifier("analyzeNotesButton")
    }

    // MARK: - Idle / re-run prompt

    private func runPrompt(subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
            startControls(runTitle: "Analyze notes")
        }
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

    // MARK: - Running (streaming + cancel) — PLAIN text while streaming (partial markdown never shown)

    private var runningView: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                ProgressView()
                Text("Analyzing your last 3 months…")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            if !model.text.isEmpty {
                // Plain while streaming: partial markdown (an unclosed ** or a lone #) must not look
                // broken mid-stream. The settled answer re-renders as markdown once complete.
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

    // MARK: - Completed / degraded (RENDERED markdown answer, optional reason line)

    private func answerView(title: String?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Text(title)
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            MarkdownText(markdown: model.text)
                .accessibilityIdentifier("noteAnalysisAnswer")
            startControls(runTitle: "Analyze again")
        }
    }

    // MARK: - Failed

    private var failedView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(model.reason ?? "Something went wrong. Please try again.", systemImage: "exclamationmark.triangle")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("noteAnalysisError")
            startControls(runTitle: "Try again")
        }
    }

    // MARK: - Cancelled

    private var cancelledView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Analysis cancelled.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if !model.text.isEmpty {
                MarkdownText(markdown: model.text)
                    .foregroundStyle(.secondary)
            }
            startControls(runTitle: "Analyze notes")
        }
    }

    // MARK: - Consent declined

    private var declinedView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Analysis needs your OK to send workout data. You can allow it any time.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .accessibilityIdentifier("noteAnalysisDeclined")
            startControls(runTitle: "Analyze notes")
        }
    }
}
