import SwiftUI
import SwiftData

/// The Readiness detail screen (v2 Phase 2 Stage 4), reached by tapping the Today
/// readiness card when access is granted. At the top, the verdict (Phase 5.4 slice 2b, HK1 as amended, HK15) — its
/// icon, label and colour, "Compared with your last 60 days", each reason with its figures, the suggestion, the
/// training context, and the "How readiness works" ⓘ beside it (`ReadinessSummaryView`, `.detail`); then the front
/// triad + the "show more" signals, each via the shared `ReadinessRow` — the raw signals stay visible beneath the
/// verdict (HK2). Beneath the verdict, the "Last 7 days" strip (`ReadinessHistoryStripView`, the daily readiness
/// history); with signs of strain (HK16, slice 3b), their own section follows it, before the triad.
///
/// Reads the `@Observable` manager's in-memory `signals` and the stored daily records. Its toolbar Refresh button (F3)
/// is a refresh the user starts, so it writes the day's record through the shared step (`ReadinessRefresh`) and the
/// one writer, `ReadinessHistoryStore` — even when this screen was opened from Settings; its refresh on appearing,
/// skipped while a fresh reading or a read still running serves it (`ReadinessFreshness`), writes nothing. Under the
/// verdict, "Read at <time>": the last completed refresh. While any readiness refresh runs
/// (`HealthKitManager.isRefreshing`, the gate's own running state — whichever screen started it), the toolbar shows the
/// small spinner, read by VoiceOver as "Refreshing", in the Refresh button's place; the button comes back when it ends.
struct ReadinessDetailView: View {
    let health: HealthKitManager
    /// The training load from FitLog's own sets, passed in by `TodayView`; nil → no training context line.
    var trainingLoad: TrainingLoadSummary? = nil

    @Environment(\.modelContext) private var modelContext

    /// The Sleep row's ⓘ opens `ReadinessExplanationSheet` with `SleepCountingExplanation`'s operator-approved text
    /// (2026-10-10).
    @State private var showSleepInfo = false
    /// The verdict's ⓘ opens "How readiness works" (operator-approved text, 2026-10-27).
    @State private var showReadinessInfo = false

    /// Front triad, LOCKED order.
    private static let triad: [ReadinessSignal] = [.sleep, .hrv, .restingHeartRate]
    /// Show-more signals, in the documented order.
    private static let more: [ReadinessSignal] = [
        .respiratoryRate, .wristTemperature, .activeEnergy, .exerciseTime, .bloodOxygen, .steps
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                // The verdict: a layer ABOVE the raw signals, never replacing them (HK2).
                verdictCard
                if let readAt = ReadinessFormat.readAt(health.lastRefreshed) {
                    Text(readAt)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.top, -8)
                }
                // The last seven sleep days (the daily readiness history), today's from the live card.
                ReadinessHistoryStripView(today: health.lastRefreshed ?? Date(),
                                          todayOutcome: health.accessState == .connected ? assessment.outcome : nil)
                strainSection

                section(title: "Readiness", signals: Self.triad)
                section(title: "More signals", signals: Self.more)
            }
            .padding()
            .padding(.bottom, 24)
        }
        .navigationTitle("Readiness")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                // While any readiness refresh runs through the gate — this screen's, or one Today or Settings started
                // — the small spinner takes the arrow's place, and there is no button to tap until it ends.
                if health.isRefreshing {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel("Refreshing")
                } else {
                    Button { Task { await refresh(.detailRefreshButton) } } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("Refresh")
                }
            }
        }
        .task { await refresh(.detailAppears) }
        .sheet(isPresented: $showSleepInfo) {
            ReadinessExplanationSheet(title: SleepCountingExplanation.title,
                                      paragraphs: SleepCountingExplanation.paragraphs)
        }
        .sheet(isPresented: $showReadinessInfo) {
            ReadinessExplanationSheet(title: ReadinessVerdictCopy.howItWorksTitle,
                                      paragraphs: ReadinessVerdictCopy.howItWorksParagraphs,
                                      detents: [.large])
        }
    }

    // MARK: - The verdict

    /// The verdict, from the same signals and deviations the rows below show, as of their refresh — the same pure
    /// assessment as the Today card's.
    private var assessment: ReadinessAssessment {
        ReadinessVerdictLogic.assess(signals: health.signals, deviations: health.deviations, strain: health.strain,
                                     trends: health.trends, trainingLoad: trainingLoad, asOf: health.lastRefreshed ?? Date(), calendar: .current)
    }

    private var verdictCard: some View {
        ReadinessSummaryView(assessment: assessment, style: .detail, onInfo: { showReadinessInfo = true })
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemBackground))
            .cornerRadius(14)
    }

    // MARK: - Signs of strain (HK16)

    /// The strain section: the line, each signal off with its figures, then the reminder that these are signs, not a
    /// diagnosis. Shown with any outcome — learning, waiting and not enough data included — and only with signs of
    /// strain.
    @ViewBuilder
    private var strainSection: some View {
        let readings = assessment.strainSignals
        if !readings.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text(ReadinessVerdictCopy.strainLine)
                    .font(.subheadline)
                    .fontWeight(.semibold)
                ForEach(readings, id: \.signal) { reading in
                    Text(ReadinessFormat.strainDetailLine(reading))
                        .font(.subheadline)
                }
                Text(ReadinessVerdictCopy.strainDisclaimer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemBackground))
            .cornerRadius(14)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("readiness-strain-section")
        }
    }

    // MARK: - Signal sections

    @ViewBuilder
    private func section(title: String, signals: [ReadinessSignal]) -> some View {
        let states = signals.compactMap { signal in
            health.signals.first { $0.signal == signal }
        }
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption)
                .fontWeight(.semibold)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
                .accessibilityIdentifier("readiness-section-\(title)")

            VStack(spacing: 10) {
                ForEach(states) { state in
                    if state.signal == .sleep {
                        ReadinessRow(
                            state: state,
                            deviation: health.deviations.first { $0.signal == state.signal },
                            onInfo: { showSleepInfo = true },
                            infoAccessibilityLabel: SleepCountingExplanation.title
                        )
                    } else {
                        ReadinessRow(state: state, deviation: health.deviations.first { $0.signal == state.signal })
                    }
                }
            }
            .padding()
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemBackground))
            .cornerRadius(14)
        }
    }

    // MARK: - Refresh

    /// On appearing, a passive request (no record; no read while a fresh reading or a read still running serves it); the
    /// Refresh button's, a user-started one that always reads and writes the day's record
    /// (`ReadinessRefreshTrigger.isPassive`, `.writesRecord`).
    private func refresh(_ trigger: ReadinessRefreshTrigger) async {
        await ReadinessRefresh.run(trigger, health: health, container: modelContext.container,
                                   trainingLoad: trainingLoad)
    }
}

/// How Priority One Workout counts sleep — the explanation behind the Readiness detail screen's Sleep ⓘ. The title and
/// the three paragraphs are the operator-approved text, VERBATIM (2026-10-10; `docs/decisions.md`, "Sleep counting: all
/// asleep time in a 6 PM-to-6 PM sleep day"); the rule they describe is LOCKED in `docs/features/healthkit.md`. Shown in
/// `ReadinessExplanationSheet`.
enum SleepCountingExplanation {
    static let title = "How \(AppName.full) counts sleep"
    static let paragraphs = [
        "\(AppName.full) adds up all the time Apple Health records as asleep — Core, Deep and REM — from 6 PM yesterday to 6 PM today. Awake time isn't counted.",
        "“Usual” is the middle value of your recent nights, counted the same way.",
        "Apple's Health app processes sleep in its own way, so its total can differ from \(AppName.full)'s by a minute or two."
    ]
}

/// A Readiness explanation — the Sleep ⓘ's "How Priority One Workout counts sleep" and the verdict ⓘ's "How readiness
/// works": a title and approved paragraphs in a dismissable sheet, in the app's existing short-sheet form
/// (`RoutineNameSheet`: a NavigationStack, a toolbar button). Its height is the caller's `detents`: the Sleep ⓘ uses
/// the default `.medium`; "How readiness works" opens at full height (`.large`), so all nine paragraphs show at once.
/// Read-only.
private struct ReadinessExplanationSheet: View {
    @Environment(\.dismiss) private var dismiss

    let title: String
    let paragraphs: [String]
    var detents: Set<PresentationDetent> = [.medium]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(title)
                        .font(.title3)
                        .fontWeight(.semibold)
                        .accessibilityAddTraits(.isHeader)
                    ForEach(paragraphs, id: \.self) { paragraph in
                        Text(paragraph)
                            .font(.body)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) { Button("Done") { dismiss() } }
            }
        }
        .presentationDetents(detents)
    }
}
