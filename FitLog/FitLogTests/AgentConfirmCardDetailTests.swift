import XCTest
import SwiftData
@testable import FitLog

/// Confirm-card detail (follow-ups b + d): the log-set/RIR/edit/delete cards must show the VARIATION (which
/// grip?), the warmup marker, and RIR; and the fresh start card is unchanged. These are code-level, store-backed
/// string constructions — so they ARE plant-and-catch targets (unlike prompt-string tests).
@MainActor
final class AgentConfirmCardDetailTests: XCTestCase {

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    private func logArgs(exerciseID: String, variationKey: String, reps: Int = 8,
                         rir: Int? = nil, setKind: String = "working", loadKg: Double? = 0) -> LogSetArgs {
        LogSetArgs(sessionID: UUID().uuidString, exerciseID: exerciseID, variationKey: variationKey,
                   reps: reps, rir: rir, setKind: setKind, loadKg: loadKg)
    }

    // MARK: - (b) Log-set card — variation + warmup + RIR

    /// PLANT-AND-CATCH: the log-set summary carries the variation subtitle, the warmup marker, and RIR.
    /// Revert summary(for:) to name-only / drop the warmup or RIR append → RED.
    func testLogSetCard_showsVariation_warmupMarker_andRIR() {
        let variationKey = "pull_up|grip_width=wide|grip_direction=overhand"   // real catalog keys → subtitle "Wide · Overhand"
        let s = ConfirmedAgentWrite.summary(for: logArgs(exerciseID: "pull_up", variationKey: variationKey,
                                                         reps: 5, rir: 2, setKind: "warmup"),
                                            displayUnit: "kg")
        // Variation label is present (computed via the SAME formatter the card uses — no hardcoded catalog text).
        let label = VariationFormatting.entryLabel(exerciseID: "pull_up", variationKey: variationKey)
        XCTAssertTrue(s.contains(label), "shows the variation label ('\(label)') so the user knows which grip — got \(s)")
        XCTAssertTrue(label.contains("Pull-up"), "sanity: the label carries the exercise name")
        XCTAssertNotEqual(VariationFormatting.entrySubtitle(exerciseID: "pull_up", variationKey: variationKey), "",
                          "sanity: this variation HAS a subtitle, so the test proves the subtitle is included")
        XCTAssertTrue(s.contains("· warmup"), "shows the warmup marker for a warmup set — got \(s)")
        XCTAssertTrue(s.contains("· RIR 2"), "shows RIR when recorded — got \(s)")
    }

    /// rir == 0 is DISTINCT from nil (load-bearing): 0 shows "RIR 0"; nil omits RIR entirely; a working set
    /// shows no warmup marker.
    func testLogSetCard_rirZeroShown_nilOmitted_workingHasNoWarmupMarker() {
        let zero = ConfirmedAgentWrite.summary(for: logArgs(exerciseID: "bench_press",
                                                            variationKey: "bench_press|angle=flat|equipment=barbell",
                                                            reps: 5, rir: 0, setKind: "working", loadKg: 60),
                                               displayUnit: "kg")
        XCTAssertTrue(zero.contains("· RIR 0"), "rir==0 is shown, not treated as nil — got \(zero)")
        XCTAssertFalse(zero.contains("· warmup"), "a working set carries no warmup marker — got \(zero)")

        let none = ConfirmedAgentWrite.summary(for: logArgs(exerciseID: "bench_press",
                                                            variationKey: "bench_press|angle=flat|equipment=barbell",
                                                            reps: 5, rir: nil, setKind: "working", loadKg: 60),
                                               displayUnit: "kg")
        XCTAssertFalse(none.contains("RIR"), "nil RIR is omitted entirely — got \(none)")
    }

    // MARK: - (b) Sibling cards — variation present

    func testSiblingCards_showVariationLabel() throws {
        let ctx = try makeContext()
        let session = WorkoutSession(dayKey: "2026-09-20")
        ctx.insert(session)
        let set = WorkoutSet(sessionID: session.id, exerciseID: "pull_up",
                             variationKey: "pull_up|grip_width=narrow|grip_direction=underhand",
                             externalLoadKg: 0, reps: 6, rir: 1, orderIndex: 1, setKind: "working", loadMode: "bodyweight")
        ctx.insert(set); try ctx.save()
        let label = VariationFormatting.entryLabel(exerciseID: "pull_up",
                                                   variationKey: "pull_up|grip_width=narrow|grip_direction=underhand")

        let rir = ConfirmedAgentWrite.summaryForSetRIR(set: set, newRIR: 2, displayUnit: "kg")
        XCTAssertTrue(rir.contains(label), "RIR card names the variation — got \(rir)")
        XCTAssertTrue(rir.contains("RIR 1 → 2"), "RIR card still shows the change (not duplicated) — got \(rir)")

        let edit = ConfirmedAgentWrite.summaryForSetEdit(
            set: set, args: SetEditArgs(target: SetTargetArgs(setID: set.id.uuidString),
                                        loadKg: nil, reps: 8, setKind: nil, loadMode: nil), displayUnit: "kg")
        XCTAssertTrue(edit.contains(label), "edit card names the variation — got \(edit)")

        let del = ConfirmedAgentWrite.summaryForSetDelete(set: set, position: 1, displayUnit: "kg")
        XCTAssertTrue(del.contains(label), "delete card names the variation — got \(del)")
        XCTAssertTrue(del.contains("· RIR 1"), "delete card carries the full per-set line incl. RIR — got \(del)")
    }

    // MARK: - (d) Fresh start — HARD INVARIANT: unchanged

    func testFreshStart_summaryUnchanged() async throws {
        let ctx = try makeContext()
        let sink = WriteProposalSink()
        let exec = WriteToolExecutor(context: ctx, sink: sink, displayUnitProvider: FixedDisplayUnitProvider("kg"))
        _ = try await exec.execute(name: "start_session", argumentsJSON: "{}")
        let summary = try XCTUnwrap(sink.proposals.first).summary
        XCTAssertEqual(summary, "Start workout for today (\(SessionFormatting.dateLabel(Date())))",
                       "a normal fresh start card is byte-identical to before — got \(summary)")
    }
}
