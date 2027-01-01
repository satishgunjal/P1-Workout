#if DEBUG
import SwiftUI
import SwiftData
import UIKit

/// Settings → Developer Tools (docs/features/settings-export.md, "The Settings screen"). The WHOLE file is `#if DEBUG`:
/// the screen, and the Settings row and group that open it, do not exist in a Release build (App Store, TestFlight).
/// Six groups — AI Provider, API Key, Coach Spend, Coach Feedback, Golden Set, Test a Failed Save. The AI Provider group
/// shows and stores the choice of provider and model (`AIProviderChoiceModel`); nothing sends on it yet. The next four
/// each hold the developer tool that was a debug card on the Settings screen. The API Key group holds one key block per
/// provider (OpenAI, then Anthropic); the OpenAI block keeps the original strings and accessibility identifiers. The last
/// group, the switch "Fail the next save", is its own view (`SettingsDeveloperFailedSaveSection`).
struct SettingsDeveloperToolsView: View {
    @Environment(\.modelContext) private var modelContext

    // Debug-only choice of AI provider and model (feature "coach-claude-provider", decision 7).
    @StateObject private var aiChoice: AIProviderChoiceModel
    // Debug-only agent API-key entry (Build H): one model per provider's key block. Not compiled into release.
    @StateObject private var keyGroup = AgentKeyGroupModel()
    // Debug-only feedback export (Build 10, agent-layer #18). The filter the export applies.
    @State private var feedbackFilter = FeedbackExportFilter()

    /// `choiceStore` is where the AI Provider group keeps the choice: nil means the app's store
    /// (`AIProviderChoiceSource.live`, resolved by the model on the main actor), else the store a caller injects.
    init(choiceStore: AIProviderChoiceStore? = nil) {
        _aiChoice = StateObject(wrappedValue: AIProviderChoiceModel(store: choiceStore))
    }

    var body: some View {
        List {
            Section {
                aiProviderContent
            } header: {
                Text("AI Provider").accessibilityIdentifier("developerHeaderAIProvider")
            }
            Section {
                agentKeyContent
            } header: {
                Text("API Key").accessibilityIdentifier("developerHeaderAPIKey")
            }
            Section {
                spendContent
            } header: {
                Text("Coach Spend").accessibilityIdentifier("developerHeaderCoachSpend")
            }
            Section {
                feedbackContent
            } header: {
                Text("Coach Feedback").accessibilityIdentifier("developerHeaderCoachFeedback")
            }
            Section {
                goldenSetRow
            } header: {
                Text("Golden Set").accessibilityIdentifier("developerHeaderGoldenSet")
            }
            SettingsDeveloperFailedSaveSection()
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Developer Tools")
        .navigationBarTitleDisplayMode(.inline)
    }

    /// The AI Provider group (decision 7): the Provider menu, the Model menu and the footnote, each its own list row.
    /// The Model menu offers the chosen provider's models, and a provider pick shows that provider's remembered model.
    /// Coach's requests do not follow the choice yet (decision 6).
    @ViewBuilder
    private var aiProviderContent: some View {
        Picker("Provider", selection: Binding(get: { aiChoice.provider },
                                              set: { aiChoice.pickProvider($0) })) {
            ForEach(aiChoice.providerOptions, id: \.self) { Text($0.displayName).tag($0) }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("aiProviderPicker")

        Picker("Model", selection: Binding(get: { aiChoice.modelId },
                                           set: { aiChoice.pickModel($0) })) {
            ForEach(aiChoice.modelOptions, id: \.self) { Text($0).tag($0) }
        }
        .pickerStyle(.menu)
        .accessibilityIdentifier("aiModelPicker")

        Text(AIProviderChoiceModel.footnote)
            .font(.caption)
            .foregroundStyle(.secondary)
            .accessibilityIdentifier("aiProviderFootnote")
    }

    /// Agent API-key entry (Build H): one key block per provider, OpenAI first, then the one footnote under both. Each
    /// block writes the SAME Keychain item `KeychainKeyProvider` reads for its provider (via `AgentKeychain`). The
    /// group is ONE list row, so every control is in the tree at once. Shown whichever provider is chosen.
    private var agentKeyContent: some View {
        VStack(alignment: .leading, spacing: 16) {
            ForEach(AgentKeyBlock.all, id: \.provider) { block in
                AgentKeyBlockView(block: block, model: keyGroup.model(for: block.provider))
            }
            Text("Debug builds only. Stored in the Keychain (after first unlock, this device only) — never synced to iCloud, never displayed. Release will use a server proxy instead.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// PER-TURN spend estimate (#14). Debug-only so raw token counts never ship: the release surface is the plain
    /// allowance on the Coach screen, per "a plain allowance, not raw tokens".
    ///
    /// **WHY per-turn at all:** a monthly total tells you a costly question happened somewhere in the last four weeks.
    /// This tells you it was the one you just asked, while you still remember what you asked — which is the only moment
    /// the information can change what you do next.
    private var spendContent: some View {
        let meter = AgentSpendMeter(context: modelContext)
        let summary = meter.summary()
        let last = meter.lastTurnEstimate()
        return VStack(alignment: .leading, spacing: 8) {
            if let last {
                Text("Last turn · \(AgentSpendSummary.money(last.usd))")
                    .font(.subheadline)
                    .accessibilityIdentifier("agentSpendLastTurn")
                Text("in \(last.turn.inputTokens) · out \(last.turn.outputTokens) · reasoning \(last.turn.reasoningTokens)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text("No turns yet this install.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("agentSpendLastTurn")
            }
            Divider()
            Text("Month total · \(summary.totalTokens) tokens across \(summary.turnCount) turns")
                .font(.caption)
                .foregroundStyle(.secondary)
            // REASONING tokens are billed and invisible in the answer; a figure that drops them is
            // not a spend figure (the Q4 benchmark: 10,725 reasoning-heavy output tokens for an
            // answer no longer than a 1,452-token run).
            Text("Reasoning tokens are billed and are included above. Each turn is priced at its own model's list price — an estimate, not a bill.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    /// FEEDBACK EXPORT (agent-layer #18, Build 10). Debug-only because it exports the raw turn log — tool-call JSON,
    /// token counts, model ids: a developer/design-session artifact, not an end-user feature (the turn log is
    /// diagnostic data, which is exactly why it is excluded from backup).
    ///
    /// The DEFAULT filter is `.all`, not rated-only: the FAILED turns worth exporting are the ones least likely to have
    /// been rated (see `FeedbackRatingFilter`). The summary line surfaces the zero-tool-call count — the
    /// ungrounded-answer signature — so the failure mode is visible before the operator even opens the file.
    private var feedbackContent: some View {
        let stats = FeedbackExporter(context: modelContext).stats()
        return VStack(alignment: .leading, spacing: 10) {
            Text("\(stats.total) turn\(stats.total == 1 ? "" : "s") logged · \(stats.unrated) unrated · \(stats.zeroToolCallTurns) made no tool call")
                .font(.subheadline)
                .accessibilityIdentifier("feedbackExportStats")

            Picker("Rating", selection: $feedbackFilter.rating) {
                ForEach(FeedbackRatingFilter.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("feedbackRatingFilter")

            Picker("Dates", selection: $feedbackFilter.date) {
                ForEach(FeedbackDateFilter.allCases) { Text($0.label).tag($0) }
            }
            .pickerStyle(.menu)
            .accessibilityIdentifier("feedbackDateFilter")

            if !stats.promptVersions.isEmpty {
                Picker("Prompt version", selection: $feedbackFilter.promptVersion) {
                    Text("All versions").tag(String?.none)
                    ForEach(stats.promptVersions, id: \.self) { Text($0).tag(String?.some($0)) }
                }
                .pickerStyle(.menu)
                .accessibilityIdentifier("feedbackVersionFilter")
            }

            Button {
                exportFeedback()
            } label: {
                Label("Export feedback…", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(.borderedProminent)
            .disabled(stats.total == 0)
            .accessibilityIdentifier("feedbackExportButton")

            Text("Debug builds only. Exports the Coach turn log — which is NOT in your backup — as a readable markdown file to share. This is how rated turns reach the design session (agent-layer #18).")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    /// Golden-set entry (agent-layer #19, Build 11). Debug-only — running it makes real, paid provider calls, so it
    /// never ships. Pushes the comparison screen.
    private var goldenSetRow: some View {
        NavigationLink {
            GoldenSetView(context: modelContext)
        } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text("Run the golden set")
                    .font(.subheadline).foregroundStyle(.primary)
                Text("\(GoldenSetCatalog.cases.count) known-good questions · measures a prompt/model change")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityIdentifier("goldenSetRow")
    }

    /// Export the Coach turn log (agent-layer #18) as a readable markdown file and share it. The same share-sheet
    /// presentation as the workout export — no second delivery mechanism.
    private func exportFeedback() {
        guard let url = try? FeedbackExporter(context: modelContext).writeTemporaryFile(feedbackFilter)
        else { return }
        let av = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        guard let scene = UIApplication.shared.connectedScenes
            .first(where: { $0.activationState == .foregroundActive }) as? UIWindowScene,
              let root = scene.keyWindow?.rootViewController else { return }
        var presenter = root
        while let presented = presenter.presentedViewController { presenter = presented }
        presenter.present(av, animated: true)
    }
}

/// One provider's key block in the API Key group: the small label, the presence line with its icon, the paste field
/// and Save / Clear. The stored key is NEVER shown — only the presence line — and the paste field is a `SecureField`
/// whose value is dropped as soon as it is saved.
private struct AgentKeyBlockView: View {
    let block: AgentKeyBlock
    @ObservedObject var model: AgentKeyDebugModel
    @State private var input = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(block.label)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .accessibilityIdentifier(block.labelID)
            HStack {
                Text(model.statusText)
                    .font(.subheadline)
                    .accessibilityIdentifier(block.statusID)
                Spacer()
                Image(systemName: model.isPresent ? "checkmark.seal.fill" : "key.slash")
                    .foregroundStyle(model.isPresent ? Color.green : Color.secondary)
            }
            SecureField(block.placeholder, text: $input)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textContentType(.oneTimeCode)   // avoid the password-autofill accessory
                .accessibilityIdentifier(block.fieldID)
            HStack {
                Button("Save") {
                    model.save(input)
                    input = ""                    // never keep the pasted value around
                }
                .buttonStyle(.borderedProminent)
                .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty)
                .accessibilityIdentifier(block.saveID)

                Button("Clear", role: .destructive) { model.clear() }
                    .buttonStyle(.bordered)
                    .disabled(!model.isPresent)
                    .accessibilityIdentifier(block.clearID)
            }
        }
    }
}
#endif
