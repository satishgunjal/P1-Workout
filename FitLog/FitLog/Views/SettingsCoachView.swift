import SwiftUI
import SwiftData

/// Settings → Coach (docs/features/settings-export.md, "The Settings screen"): five groups in order — Permissions,
/// Usage, Memory, Conversation, Data — holding Coach's controls. Settings hosts Coach's controls, not an agent surface
/// (`docs/features/coach.md` C6). The Permissions group is its own view (`SettingsCoachPermissionsGroup`). The
/// clear-conversation confirmation and the delete-all alert are attached to their buttons.
struct SettingsCoachView: View {
    /// Operator-set monthly Coach ceiling, USD (#14). `@AppStorage` so the Stepper writes the SAME key
    /// `UserDefaultsAgentSpendCapStore` reads — one key, no second source of truth.
    @AppStorage(UserDefaultsKeys.agentMonthlyCapUSD) private var agentMonthlyCapUSD = UserDefaultsKeys.defaultMonthlyCapUSD
    @Environment(\.modelContext) private var modelContext

    /// Read with `@Query` so the Memory row's count is current when the user comes back from Coach Memory.
    @Query private var memories: [AgentMemory]

    /// Clear-conversation confirm (L14, Build 9a). Deliberate action → a confirmation that says the
    /// conversation is HIDDEN, not deleted, and cannot be un-cleared here.
    @State private var showClearConversationConfirm = false
    @State private var showDeleteAllCoachDataConfirm = false

    /// Called after the limit changes and after a delete-all, so the Settings main screen redraws its Coach row (the
    /// month's estimate against the limit), which no longer reads any state of this screen.
    let onUsageChanged: () -> Void

    var body: some View {
        List {
            SettingsCoachPermissionsGroup()
            usageGroup
            memoryGroup
            conversationGroup
            dataGroup
        }
        .listStyle(.insetGrouped)
        .navigationTitle("Coach")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: agentMonthlyCapUSD) { _, _ in onUsageChanged() }
    }

    // MARK: - Usage (agent-layer #14 — the client half)

    /// The allowance, in plain language. **Lives in SETTINGS, not in Coach** — see
    /// `docs/decisions.md` 2026-08-21. Coach has exactly two controls (L8) and its conversation area
    /// must not compete with the answer; an allowance is a standing fact checked occasionally, which is
    /// what Settings is for. Coach only ever mentions spend on the one path where it must: the send that
    /// the cap blocked.
    ///
    /// Every figure is COMPUTED from the token counts on `AgentTurn` — nothing is stored.
    private var usageGroup: some View {
        let summary = AgentSpendMeter(context: modelContext).summary()
        return Section {
            VStack(alignment: .leading, spacing: 10) {
                Text(summary.headline)
                    .font(.subheadline)
                    .accessibilityIdentifier("coachUsageHeadline")
                // ⚠️ NOT `.orange` for the at-cap case: FitLog's ACCENT COLOUR IS ORANGE, so
                // `isAtCap ? .orange : .accentColor` was a conditional that could not express a
                // difference — caught by looking at the committed capture. `.red` actually reads as a
                // stop. Colour is the secondary signal regardless: the at-cap state is also stated in
                // words below, because colour alone must never carry the meaning.
                ProgressView(value: summary.fractionUsed)
                    .tint(summary.isAtCap ? Color.red : Color.accentColor)
                Text(summary.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("coachUsageDetail")

                if summary.isAtCap {
                    Text(summary.capReachedMessage)
                        .font(.caption)
                        .foregroundStyle(Color.orange)
                        .accessibilityIdentifier("coachUsageAtCap")
                }
            }

            Stepper(value: $agentMonthlyCapUSD, in: 0...200, step: 5) {
                Text("Monthly limit · \(AgentSpendSummary.money(agentMonthlyCapUSD))")
                    .font(.subheadline)
            }
            .accessibilityIdentifier("coachUsageCapStepper")
        } header: {
            Text("Usage").accessibilityIdentifier("coachHeaderUsage")
        } footer: {
            // HONEST FRAMING, deliberately in the shipped copy and not only in the docs: this is a
            // guardrail against one runaway sitting, not a boundary. Reinstalling resets it.
            Text("An estimate from this app's own usage, not a bill. The limit stops Coach on this device only — reinstalling resets it. Set $0 to pause Coach.")
        }
    }

    // MARK: - Memory (agent-layer #17 — the UI half)

    /// Entry point to the durable-memory list. #17 requires memory be VISIBLE and individually deletable,
    /// because a stored fact reaches every prompt and a wrong one has no other escape — this group's row is
    /// that door.
    private var memoryGroup: some View {
        Section {
            NavigationLink {
                AgentMemoryView(context: modelContext)
            } label: {
                LabeledContent("What Coach Remembers", value: SettingsRowValues.memoryFacts(memories.count))
            }
            .accessibilityIdentifier("coachMemoryRow")
        } header: {
            Text("Memory").accessibilityIdentifier("coachHeaderMemory")
        } footer: {
            Text("Coach uses these facts on every question.")
        }
    }

    // MARK: - Conversation (L14 — clear the visible conversation)

    /// The clear-conversation control (L14). It **does not delete anything** — it records a cutoff so
    /// Coach hides the older conversation, in BOTH the visible thread and the prompt window. It lives in
    /// SETTINGS, not in Coach, so nothing in the chat surface implies threads are objects to manage; and
    /// the copy is honest that it cannot be undone here.
    private var conversationGroup: some View {
        Section {
            Button(role: .destructive) {
                showClearConversationConfirm = true
            } label: {
                Text("Clear Conversation")
            }
            .accessibilityIdentifier("clearConversationButton")
            .confirmationDialog("Clear conversation?",
                                isPresented: $showClearConversationConfirm, titleVisibility: .visible) {
                Button("Clear", role: .destructive) {
                    UserDefaultsConversationCutoff().setCutoff(Date())
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This hides the conversation — it doesn't delete anything, and it can't be undone here. "
                    + "New questions start a fresh conversation.")
            }
        } header: {
            Text("Conversation").accessibilityIdentifier("coachHeaderConversation")
        } footer: {
            Text("Hides your Coach conversation from the screen and from what Coach reads next. Your "
                + "rated answers are kept, and this can't be undone here.")
        }
    }

    // MARK: - Data (agent-layer #17 — delete all Coach data)

    /// Delete all Coach data (agent-layer #17, Build 9d). Unlike Clear Conversation (which only hides),
    /// this REMOVES everything Coach holds. The confirm NAMES what goes — the user is about to lose things
    /// they may not know exist — using the deliberate-action confirm pattern restore uses; it is
    /// irreversible. See `Agent/AgentDataEraser.swift` for the exact scope and the device-preference line.
    private var dataGroup: some View {
        Section {
            Button(role: .destructive) {
                showDeleteAllCoachDataConfirm = true
            } label: {
                Text("Delete All Coach Data")
            }
            .accessibilityIdentifier("deleteAllCoachDataButton")
            .alert("Delete all Coach data?", isPresented: $showDeleteAllCoachDataConfirm) {
                Button("Delete", role: .destructive) { deleteAllCoachData() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This permanently deletes your Coach conversation history and any saved diagnostic runs. "
                    + "Your stored memory facts (delete those in Coach Memory), your consent, and your settings "
                    + "are kept. It also resets this month's Coach usage figure, since that's calculated from the "
                    + "deleted conversation. This can't be undone.")
            }
        } header: {
            Text("Data").accessibilityIdentifier("coachHeaderData")
        } footer: {
            Text("Permanently deletes your Coach conversation history and any saved diagnostic runs. Your "
                + "stored memory facts, consent, and other settings are kept — delete individual facts in "
                + "Coach Memory above. This can't be undone.")
        }
    }

    /// Erase all Coach data via `CoachDataModel` (which toasts + reports no success on failure, the LOCKED
    /// CRUD discipline). No optimistic success. Then tells the main screen to redraw its Coach row.
    private func deleteAllCoachData() {
        _ = CoachDataModel(context: modelContext).eraseAll()
        onUsageChanged()
    }
}
