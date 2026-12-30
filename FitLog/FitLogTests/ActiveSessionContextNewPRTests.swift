import XCTest
import SwiftData
@testable import FitLog

/// P22 — the workout in progress marks its new records (decision 24; docs/features/agent-layer.md "Messages sent each
/// turn"). The ACTIVE WORKOUT SESSION block's line of a WORKING set that strictly beats every earlier set of its
/// variation — the finished history and this workout's earlier working sets — ends, before its id, with
/// " · new PR: " and its kinds in the fixed order best e1RM, heaviest, best volume, most reps. A tie and a warm-up
/// carry no mark, and the set's label never carries it.
@MainActor
final class ActiveSessionContextNewPRTests: XCTestCase {

    private let benchKey = "bench_press|angle=flat|equipment=barbell"

    private func makeContext() throws -> ModelContext {
        let schema = Schema(fitLogModels)
        let config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true, cloudKitDatabase: .none)
        return ModelContext(try ModelContainer(for: schema, configurations: [config]))
    }

    /// History: a finished workout's working 100 kg × 5. The active workout, in orderIndex order: a WARM-UP 120 × 1
    /// (heavier than anything, but a warm-up), 100 × 5 (ties every record), 105 × 3 (heaviest only), 110 × 5 (best
    /// e1RM, heaviest, best volume — its 5 reps tie) and 60 × 9 (most reps only: 540 kg is below 110 × 5's 550).
    /// PLANT: give the mark for a tie (`>=`), mark a warm-up, or change the kinds' order → RED.
    func testBlock_marksNewRecordsInKindOrder_neverATieOrAWarmup() throws {
        let ctx = try makeContext()
        let start = Date(timeIntervalSince1970: 1_798_000_000)
        let finished = WorkoutSession(startedAt: start, finishedAt: start.addingTimeInterval(3600),
                                      dayKey: "2026-12-01", status: "finished", lastInteractionAt: start,
                                      bodyweightKg: 80)
        ctx.insert(finished)
        ctx.insert(WorkoutSet(sessionID: finished.id, exerciseID: "bench_press", variationKey: benchKey,
                              externalLoadKg: 100, reps: 5, orderIndex: 0, setKind: "working",
                              loggedAt: start.addingTimeInterval(600), loadMode: LoadMode.external.rawValue))

        let activeStart = start.addingTimeInterval(7 * 86_400)
        let active = WorkoutSession(startedAt: activeStart, dayKey: "2026-12-08", status: "active",
                                    lastInteractionAt: activeStart, bodyweightKg: 80)
        ctx.insert(active)
        let plan: [(kg: Double, reps: Int, kind: String)] = [
            (120, 1, "warmup"), (100, 5, "working"), (105, 3, "working"), (110, 5, "working"), (60, 9, "working"),
        ]
        let sets = plan.enumerated().map { index, row in
            WorkoutSet(sessionID: active.id, exerciseID: "bench_press", variationKey: benchKey,
                       externalLoadKg: row.kg, reps: row.reps, orderIndex: index, setKind: row.kind,
                       loggedAt: activeStart.addingTimeInterval(Double(index + 1) * 120),
                       loadMode: LoadMode.external.rawValue)
        }
        sets.forEach { ctx.insert($0) }
        try ctx.save()

        let context = StoreActiveSessionContext(context: ctx, displayUnitProvider: FixedDisplayUnitProvider("kg"))
            .current()
        let block = ActiveSessionContext.block(for: context, now: activeStart.addingTimeInterval(3600),
                                               timeZone: TimeZone(identifier: "UTC") ?? .gmt,
                                               locale: Locale(identifier: "en_US"))
            .replacingOccurrences(of: "\u{202F}", with: " ")
        let setLines = block.components(separatedBy: "\n").filter { $0.hasPrefix("    ") }
        XCTAssertEqual(setLines, [
            "    1) 120 kg × 1 · warmup  id: \(sets[0].id.uuidString)",
            "    2) 100 kg × 5  id: \(sets[1].id.uuidString)",
            "    3) 105 kg × 3 · new PR: heaviest  id: \(sets[2].id.uuidString)",
            "    4) 110 kg × 5 · new PR: best e1RM, heaviest, best volume  id: \(sets[3].id.uuidString)",
            "    5) 60 kg × 9 · new PR: most reps  id: \(sets[4].id.uuidString)",
        ], block)

        let refs = try XCTUnwrap(context?.entries.first?.sets)
        XCTAssertEqual(refs.map(\.label), ["120 kg × 1 · warmup", "100 kg × 5", "105 kg × 3", "110 kg × 5", "60 kg × 9"],
                       "the label never carries the mark")
        XCTAssertEqual(refs.map(\.newPRKinds), [[], [], [.heaviest], [.e1RM, .heaviest, .volume], [.reps]])
    }
}
