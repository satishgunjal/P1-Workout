import Foundation
import SwiftData

/// All SwiftData models. SwiftData infers the schema from the live model
/// classes and performs lightweight migration automatically when optional
/// properties are added (no explicit migration plan required for that case).
///
/// History:
///   v2.0 — WorkoutSet.attributesData, rir, ExerciseNote
///   v3.0 — WorkoutSession.restEndsAt: Date?
///   v4.0 — ExerciseNote.variationKey: String (note identity is now per-variation triple)
///   v5.0 — BodyweightEntry (standalone weigh-in log). Adding a new model is a
///          lightweight migration; the per-session bodyweightKg → entry copy is a
///          guarded one-time launch pass (BodyweightBackfill), not a custom stage.
///   v6.0 — ExerciseNote.audioPath: String?, durationSec: Double? (voice notes).
///          Adding two OPTIONAL fields is a lightweight migration (no plan, no
///          backfill) — pre-v6 notes migrate with both fields nil. Proven by
///          VoiceNoteMigrationTests against a committed v5 store fixture.
///   v7.0 — WorkoutSession.audioPath: String?, durationSec: Double? (session-level
///          voice note). Same lightweight pattern as v6 — pre-v7 sessions migrate with
///          both nil. Proven by SessionVoiceNoteMigrationTests against a committed v6
///          store fixture (store-v6.sqlite).
///   v8.0 — Routine + RoutineExercise (routines/templates, Phase 2b). Adding two NEW
///          models is a lightweight migration (like the v5 BodyweightEntry model-add) —
///          no field-add on an existing model, no plan, no backfill; pre-v8 stores gain
///          two empty tables. Proven by RoutineMigrationTests against a committed v7
///          store fixture (store-v7.sqlite).
///   v9.0 — WorkoutSet.loadMode: String?, stackPosition: Int?, bandLabel: String?
///          (explicit load mode, Phase 4 Build 1). Three OPTIONAL field-adds =
///          lightweight migration (v6/v7 pattern; pre-v9 rows migrate all nil), PLUS a
///          guarded one-time launch backfill (LoadModeBackfill.run, flag
///          didBackfillLoadModeV9) resolving loadMode for existing rows via resolveLoadMode.
///          Proven by LoadModeMigrationTests against the committed real-device store-v8.sqlite.
///          The semantic store version is `fitLogStoreSchemaVersion` (Data/StoreSchemaVersion.swift),
///          kept in lockstep with this list + guarded by StoreSchemaStampTests' drift check.
///   v10.0 — CustomExercise (user-defined exercises, Phase 4 Build 3a). Adding ONE new model is a
///          lightweight migration (v5/v8 model-add pattern) — no field-add on an existing model, no
///          plan, no backfill; pre-v10 stores gain one empty table. Proven by CustomExerciseMigrationTests
///          against a DERIVED store-v9.sqlite fixture (migrated from the real store-v8 — see docs/data-model.md).
///   v11.0 — AgentTurn (agent turn/action log, Phase 5.1 Build A). Adding ONE new model is a
///          lightweight migration (the same v5/v8/v10 model-add pattern) — no field-add on an existing
///          model, no plan, no backfill; pre-v11 stores gain one empty table. AgentTurn is a standalone
///          log with NO relationships and is EXCLUDED from backup (diagnostics, not user data). Proven by
///          AgentTurnMigrationTests against a committed store-v10.sqlite fixture (its own fixture — each
///          schema change gets one; see docs/data-model.md).
///   v12.0 — AgentMemory (durable user-stated facts, Phase 5.2 Build 8). Adding ONE new model is a
///          lightweight migration (the same v5/v8/v10/v11 model-add pattern) — no field-add on an existing
///          model, no plan, no backfill; pre-v12 stores gain one empty table. AgentMemory is standalone
///          with NO relationships and — unlike AgentTurn — is INCLUDED in backup (user data). Proven by
///          AgentMemoryMigrationTests against a committed store-v11.sqlite fixture (its own fixture,
///          derived from store-v10 under the v11 schema; see docs/data-model.md).
///   v13.0 — ReadinessDay (the daily readiness history, Phase 5.4). Adding ONE new model is a lightweight migration
///          (the same v5/v8/v10/v11/v12 model-add pattern) — no field-add on an existing model, no plan, no backfill;
///          pre-v13 stores gain one empty table. ReadinessDay is standalone with NO relationships, one record per sleep
///          day (`dayKey` unique), and — like AgentTurn — EXCLUDED from backup (no DTO): it stays in the iPhone's own
///          device backup only. Proven by ReadinessDayMigrationTests against the committed store-v12.sqlite fixture
///          (its first migration consumer; see docs/data-model.md).
///   v14.0 — Routine.weekdayMask: Int? (routines linked to weekdays). ONE optional field-add = a lightweight migration
///          (the v6/v7/v9 field-add pattern) — no plan, no backfill; every pre-v14 routine migrates nil (no weekdays).
///          Proven by RoutineWeekdaysMigrationTests against its own committed store-v13.sqlite fixture (store-v12
///          opened once under the v13 schema; see docs/data-model.md).
let fitLogModels: [any PersistentModel.Type] = [
    WorkoutSession.self,
    WorkoutSet.self,
    ExerciseNote.self,
    BodyweightEntry.self,
    Routine.self,
    RoutineExercise.self,
    CustomExercise.self,
    AgentTurn.self,
    AgentMemory.self,
    ReadinessDay.self,
]
