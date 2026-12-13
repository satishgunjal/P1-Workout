#if DEBUG
import SwiftUI
import SwiftData

/// The golden-set screen (agent-layer #19, Build 11) — `#if DEBUG`, an operator tool, compiled out of
/// release. Runs the set against the current provider and shows each NEW answer beside its stored
/// KNOWN-GOOD for MANUAL side-by-side reading (Q10 — no automated scoring). Reached from a `#if DEBUG`
/// Settings row.
///
/// **No live call is ever automatic.** Answers appear only after an explicit Run tap; the run is
/// interruptible, and a partial run reads as partial. The screen renders fine with no run at all (it shows
/// the known-good targets and the last recorded run, if any).
struct GoldenSetView: View {
    @State private var runner: GoldenRunner
    /// The last run loaded from disk on appear — shown until a fresh run replaces it.
    @State private var loaded: GoldenRunRecord?

    private let set = GoldenSetCatalog.shared
    private let store = GoldenRunStore()
    private let estimateUSD = GoldenTokenEstimate.estimatedUSD(
        cases: GoldenSetCatalog.cases.count, prices: AgentConfiguration().prices)

    init(context: ModelContext) {
        _runner = State(initialValue: GoldenSetComposition.makeRunner(context: context))
    }

    private var currentRun: GoldenRunRecord? { runner.record ?? loaded }
    private var pairs: [GoldenPair] { GoldenComparison.pairs(set: set, run: currentRun) }

    var body: some View {
        List {
            Section {
                runControls
            } footer: {
                Text("Runs \(set.cases.count) questions against the current provider — a real call each, an "
                    + "estimated \(AgentSpendSummary.money(estimateUSD)) total at the configured prices. "
                    + "Golden runs are NOT counted in the Coach Usage meter and never appear in the Coach "
                    + "thread. Read each new answer against its known-good target below.")
            }

            Section {
                Text(GoldenComparison.provenance(currentRun))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .accessibilityIdentifier("goldenProvenance")
            } header: {
                Text("This run's inputs")
            }

            ForEach(pairs) { pair in
                Section {
                    labelled("Known-good", pair.knownGood, tint: .secondary)
                    if let answer = pair.newAnswer {
                        labelled("New answer", answer, tint: .primary)
                    } else {
                        Text("Not run yet")
                            .font(.subheadline).foregroundStyle(.tertiary)
                    }
                } header: {
                    Text(pair.question)
                        .textCase(nil)
                        .accessibilityIdentifier("goldenCase-\(pair.caseId)")
                } footer: {
                    Text(pair.source).font(.caption2)
                }
            }
        }
        .navigationTitle("Golden Set")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { if loaded == nil { loaded = store.latest() } }
    }

    private var runControls: some View {
        HStack(spacing: 14) {
            if runner.phase == .running {
                Button(role: .destructive) { runner.stop() } label: {
                    Label("Stop", systemImage: "stop.fill")
                }
                .accessibilityIdentifier("goldenStopButton")
                Spacer()
                Text("\(runner.completed) / \(runner.total)")
                    .font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
                    .accessibilityIdentifier("goldenProgress")
            } else {
                Button { runner.start() } label: {
                    Label("Run \(set.cases.count) questions", systemImage: "play.fill")
                }
                .accessibilityIdentifier("goldenRunButton")
                Spacer()
                Text("~\(AgentSpendSummary.money(estimateUSD))")
                    .font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private func labelled(_ label: String, _ text: String, tint: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label).font(.caption.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
            Text(text).font(.subheadline).foregroundStyle(tint)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Composition root for the runner — the ONLY place a real provider is wired for golden runs, and it is
/// `#if DEBUG`. Under `-uitestGoldenSet` the runner is inert (a scripted provider that is never tapped in
/// the screenshot flow, which only renders a seeded past run); production wires the real provider + key.
enum GoldenSetComposition {
    @MainActor
    static func makeRunner(context: ModelContext, choice: AIProviderChoiceStore? = nil) -> GoldenRunner {
        // Every `-uitest…` argument has effect only in DEBUG SIMULATOR builds (2026-10-04); this file is already
        // DEBUG-only, so on a physical device the golden runner always gets the real provider.
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-uitestGoldenSet") {
            return GoldenRunner(context: context, makeProvider: { ScriptedAgentProvider(.fail) })
        }
        #endif
        return GoldenRunner(context: context, makeProvider: {
            AIProviderSending.makeProviderForCurrentChoice(choice: choice)
        })
    }
}
#endif
