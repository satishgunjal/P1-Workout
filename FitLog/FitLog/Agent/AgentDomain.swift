import Foundation

/// The DOMAIN MODEL (agent-layer component #4, Phase 5.2 Build 5) — plain Swift value types describing
/// FitLog concepts in the agent's terms, sitting between the store and the tool layer.
///
/// **WHY IT EXISTS.** The registry used to hand-assemble a `[String: Any]` per tool, so every tool
/// re-implemented the unit suffixing, the three-state envelope, and the note shape at its own call
/// site. Build 7 roughly doubles the tool count; written that way, each new tool would re-derive those
/// conventions and each would be a fresh chance to get one wrong. With these types a new tool builds a
/// value and calls one encoder — it writes a TOOL, not JSON.
///
/// ## The rules these types obey
///
/// 1. **NOT `@Model`, NOT SwiftData.** Plain values. Nothing here is fetched, saved, or observed, and
///    a schema change cannot reach the agent through them — that insulation is the point of #4.
/// 2. **R1 — Swift owns every figure, and these types own NONE of them.** They CARRY metrics computed
///    by `WorkoutRepository` / `SetFormatting` (the LOCKED metric code) and never compute one. There is
///    deliberately no arithmetic in this file: no summing, no averaging, no rounding, no conversion. A
///    test asserts the figures equal what the repository returns for the same input, so an accidental
///    calculation here would fail rather than quietly become a second source of truth.
/// 3. **EVERY FIGURE IS ALREADY IN THE USER'S DISPLAY UNIT, and the value knows which.** These types
///    sit on the DISPLAY side of the boundary CLAUDE.md rule #4 draws: storage is kg, and tool output is
///    a display surface because the model copies it into text the user reads (Build I). Conversion still
///    happens EXACTLY ONCE, in the registry's builder via the injected `DisplayUnitProviding` seam,
///    before a value is constructed. **Nothing in this file converts.**
///    **WHY display and not kg:** these types also carry NOTATION STRINGS from `SetFormatting`, which are
///    rendered text with the unit already baked in ("132.5 lbs × 8"). A type holding kg numbers beside
///    lbs notation would be the mixed-unit value the prompt for this build warns against — worse than
///    the inline JSON it replaces. One unit per value, stated in the value.
/// 4. **`loadKind` governs load semantics; `loadType` answers equipment questions and is ABSENT here.**
///    Build 3e spent a whole build separating those (`docs/features/exercise-catalog.md`, STANDING
///    RULE). No type in this file carries a `loadType`, and none should gain one: whether e1RM applies,
///    whether a set has kilograms at all, and how a load is written are all `loadKind` questions.
/// 5. **The three-state envelope is unchanged** — `data` / `empty` / `unavailable` still comes from
///    `ToolResult` in the registry. These types produce the PAYLOAD for the `data` case only, so the
///    permission-gated 5.4 tools reuse the envelope without a retrofit.
///
/// ## What is deliberately NOT modelled
///
/// **The health-aligned day** that component #4 also names. There are no health tools until 5.4, so its
/// real shape is unknown; a type invented now would be guessed, and a wrong guess is worse than nothing
/// because Build 7 and 5.4 would build around it. Likewise nothing was added on spec for Build 7 — those
/// tools will discover their own shapes by being written.

// MARK: - Unit

/// The display unit a domain value's figures are expressed in, and the field-name suffix that goes with
/// it. Wrapping this in a type is what stops a tool hand-writing `"volumeKg"` and getting it wrong for
/// an lbs user — the mistake Build I was spent fixing.
struct AgentUnit: Equatable {
    /// "kg" | "lbs" — emitted as the result's `unit` field.
    let token: String

    /// "Kg" | "Lbs" — the camel-case suffix for a weight field name.
    var suffix: String { token == "lbs" ? "Lbs" : "Kg" }

    /// `key("volume")` → `"volumeKg"` / `"volumeLbs"`.
    func key(_ base: String) -> String { base + suffix }

    static let kilograms = AgentUnit(token: "kg")
    static let pounds = AgentUnit(token: "lbs")
}

// MARK: - Exercises

/// One exercise the user has actually logged, with the variations they used. Carries NO metrics —
/// `list_exercises` exists to hand the model exact ids, not numbers.
struct AgentExerciseSummary {
    let exerciseId: String
    let name: String
    /// LOAD SEMANTICS: external | externalAdded | stack | band. NOT equipment (rule 4 above).
    let loadKind: String
    let variationsUsed: [String]

    var jsonObject: [String: Any] {
        ["exerciseId": exerciseId, "name": name, "loadKind": loadKind, "variationsUsed": variationsUsed]
    }
}

/// How many sessions in a period contained a given exercise (through a WORKING set), with that exercise's working
/// sets and their volume.
struct AgentExerciseSessionCount {
    let exerciseId: String
    let name: String
    let sessions: Int
    /// The exercise's working sets in the period's workouts (stack/band included; warm-ups never).
    let workingSets: Int
    /// The volume of those working sets, in the display unit; nil — the key absent — when it is 0 and a working set
    /// brought no kilograms (stack/band, or a bodyweight set whose workout stored no body weight).
    let volume: Double?
    /// The exercise's stack/band working sets; encoded only when above 0.
    let excludedSetCount: Int

    func jsonObject(unit: AgentUnit) -> [String: Any] {
        var object: [String: Any] = ["exerciseId": exerciseId, "name": name, "sessions": sessions,
                                     "workingSets": workingSets]
        if let volume { object[unit.key("volume")] = volume }
        if excludedSetCount > 0 { object["excludedSetCount"] = excludedSetCount }
        return object
    }
}

// MARK: - Notes

/// A note as the agent sees it. THREE outcomes exist in the app and only two are values: delimited user
/// text, or a voice stub. "No note" is the ABSENCE of this value (nil), never an empty one — an empty
/// string would read to the model as "the user wrote nothing", which is a different claim from "there is
/// no note here".
struct AgentNote {
    enum Kind: String { case text, voice }
    let kind: Kind
    /// **Already finished text.** For `.text` it is DELIMITED (R6 — note text is data, never an
    /// instruction); for `.voice` it is the "voice note, Ns, no transcript" stub. The delimiting lives in
    /// the builder, in one place: a type that could be constructed with raw user text would make R6
    /// depend on every call site remembering.
    let text: String

    /// Whether a RECORDING exists for this note (Build 7a).
    ///
    /// **WHY THIS FIELD HAD TO EXIST.** Until 2026-08-22 the only audio signal in tool output was the
    /// voice-only fallback string, which fires only when a note has audio AND NO text. On-device
    /// transcription writes the spoken words into `text`, so a dictated note has both — the fallback
    /// never fires and the audio was invisible. Asked how many notes were voice, Coach answered "0
    /// sessions and 0 exercises" against a real store holding 6 and 5. The model was not wrong; the
    /// tools could not see it. `kind` answers "was this typed or is it a bare recording"; this answers
    /// "is there a recording", and they are different questions.
    let hasAudio: Bool

    /// Recording length in **SECONDS**. NEVER unit-converted — `docs/metrics.md`'s rule for rest time
    /// and RIR applies: a duration is not a kilogram. nil when there is no recording.
    let durationSeconds: Int?

    var jsonObject: [String: Any] {
        var object: [String: Any] = ["kind": kind.rawValue, "text": text, "hasAudio": hasAudio]
        // Named for its unit, like every other measured field in a tool result. Omitted rather than
        // zeroed when there is no recording: "no audio" and "a zero-length recording" differ.
        if let durationSeconds { object["audioSeconds"] = durationSeconds }
        return object
    }
}

/// A note attached to one exercise within a session. Encodes FLAT (the note's fields beside the
/// exercise's), which is how the shipped tool output has always looked.
struct AgentExerciseNote {
    let exerciseId: String
    let name: String
    let note: AgentNote

    var jsonObject: [String: Any] {
        var object = note.jsonObject
        object["exerciseId"] = exerciseId
        object["name"] = name
        return object
    }
}

// MARK: - Sets and sessions

/// One VARIATION's BEST working set within one session, in notation, with its e1RM when e1RM applies.
/// One per variation, never one per whole exercise: e1RM is per variation (metrics.md, LOCKED), so the sets of
/// two variations are never compared.
///
/// `e1RM` is nil for a bodyweight-added exercise — that is `loadKind` deciding, per metrics.md, not this
/// type deciding. Nil means "not defined for this exercise", never zero.
struct AgentBestSet {
    let exerciseId: String
    let name: String
    let variationKey: String
    /// `VariationFormatting.entryLabel(exerciseID:variationKey:)` — "Bench Press · Incline · Dumbbell".
    let label: String
    /// Rendered by `SetFormatting`, in the display unit, with the unit token where a weight is present
    /// ("132.5 lbs × 8") and without one where there is no weight ("BW × 8", "Stack 5 × 5").
    let notation: String
    let e1RM: Double?

    func jsonObject(unit: AgentUnit) -> [String: Any] {
        var object: [String: Any] = ["exerciseId": exerciseId, "name": name, "variationKey": variationKey,
                                     "label": label, "bestSet": notation]
        if let e1RM { object[unit.key("e1RM")] = e1RM }
        return object
    }
}

/// One session's headline facts: what it cost, how it felt, and what the user said about it.
/// Shared by `get_noted_sessions` and `get_session_detail`, which is why it is a type rather than a
/// function returning a dictionary — the two tools cannot drift apart.
struct AgentSessionSummary {
    let sessionId: UUID
    /// Calendar day key, `yyyy-MM-dd`.
    let date: String
    let volume: Double
    /// True when a bodyweight set had no recorded bodyweight, so volume fell back to reps-only.
    let volumeIsPartial: Bool
    /// Sets carrying no kilograms (stack/band) and therefore excluded from volume.
    let excludedSetCount: Int
    /// The plain-language "N sets not counted (stack/band)" line, when there is one.
    let excludedVolumeNote: String?
    let durationMinutes: Int?
    /// Volume per exact wall-clock minute, in the display unit — the Analytics chart's figure. Absent when there is
    /// no end, the workout is shorter than 60 seconds, or there is no volume.
    let densityPerMinute: Double?
    /// Mean RIR over working sets that recorded one. Nil-RIR sets are excluded; a recorded 0 is kept.
    let averageRIR: Double?
    let sessionNote: AgentNote?
    let exerciseNotes: [AgentExerciseNote]
    /// One entry per variation trained, in the order the builder chose.
    let bestSets: [AgentBestSet]

    func jsonObject(unit: AgentUnit) -> [String: Any] {
        var object: [String: Any] = [
            "sessionId": sessionId.uuidString,
            "date": date,
            "unit": unit.token,
            unit.key("volume"): volume,
            "volumeIsPartial": volumeIsPartial,
            "excludedSetCount": excludedSetCount,
            "bestSetsPerVariation": bestSets.map { $0.jsonObject(unit: unit) },
        ]
        // Optionals are OMITTED rather than emitted as null: an absent duration and a zero duration are
        // different facts, and a null would invite the model to read one as the other.
        if let durationMinutes { object["durationMinutes"] = durationMinutes }
        if let densityPerMinute { object[unit.key("density") + "PerMin"] = densityPerMinute }
        if let averageRIR { object["averageRIR"] = averageRIR }
        if let excludedVolumeNote { object["excludedVolumeNote"] = excludedVolumeNote }
        if let sessionNote { object["sessionNote"] = sessionNote.jsonObject }
        object["exerciseNotes"] = exerciseNotes.map { $0.jsonObject }
        return object
    }
}

/// One variation within a session: every set in notation, plus the LOCKED per-variation metrics.
///
/// e1RM is per-variation and is never summed or averaged across variations (metrics.md, LOCKED) — which
/// is precisely why it lives HERE, on the variation, and not on the session.
struct AgentSessionVariation {
    let exerciseId: String
    let name: String
    let variationKey: String
    /// LOAD SEMANTICS only (rule 4).
    let loadKind: String
    /// Every set of this variation, oldest first, rendered by `SetFormatting` in the display unit.
    let setNotations: [String]
    let volume: Double
    let e1RM: Double?
    /// One entry per set, in the order of `setNotations`: position within this variation, the same line,
    /// and the stored set id — so Coach can address a set of a finished workout. Defaulted only so a
    /// metrics-only value can be built without sets; the registry always fills it.
    var setRefs: [AgentPastWorkoutSetRef] = []

    func jsonObject(unit: AgentUnit) -> [String: Any] {
        var metrics: [String: Any] = [unit.key("volume"): volume]
        if let e1RM { metrics[unit.key("e1RM")] = e1RM }
        return [
            "exerciseId": exerciseId,
            "name": name,
            "variationKey": variationKey,
            "loadKind": loadKind,
            "unit": unit.token,
            "sets": setNotations,
            "setRefs": setRefs.map { $0.jsonObject },
            "metrics": metrics,
        ]
    }
}

/// A session plus its per-variation breakdown — the expensive one-session view.
struct AgentSessionDetail {
    let summary: AgentSessionSummary
    let variations: [AgentSessionVariation]

    func jsonObject(unit: AgentUnit) -> [String: Any] {
        var object = summary.jsonObject(unit: unit)
        object["variations"] = variations.map { $0.jsonObject(unit: unit) }
        return object
    }
}

// MARK: - Ranges and trends

/// The big-picture view of a range.
struct AgentTrainingSummary {
    let sessionCount: Int
    /// Day keys of the first and last session in the range.
    let from: String
    let to: String
    let perExerciseSessionCounts: [AgentExerciseSessionCount]
    let totalVolume: Double
    /// True ONLY when a kg-bearing working set could not be weighed (a bodyweight set whose workout stored no body
    /// weight), so the volume leaves it out. A stack/band set never sets it — it is in `excludedSetCount`.
    let volumeIsPartial: Bool
    /// The stack/band working sets of the range's workouts — no kilograms, so excluded from the volume. Always
    /// encoded, 0 included.
    let excludedSetCount: Int
    /// The plain-language "N sets not counted (stack/band)" line (`SetFormatting.excludedVolumeNote`), when there is
    /// one; nil (and omitted) when nothing was excluded.
    let excludedVolumeNote: String?
    /// EVERY finished session's date + id in the range, NEWEST FIRST — note-gated or not (Build 7d). This
    /// is the gap it closes: `get_noted_sessions` shows only NOTED sessions, so an un-noted session's date
    /// and id were unreachable by any tool. Capped below the true total when large (see `sessionsNote`);
    /// `sessionCount` above is ALWAYS the true total, capped or not.
    let sessions: [AgentSessionDate]
    /// Non-nil ONLY when `sessions` was capped below the true total — states the cap and that an earlier
    /// period gives the older dates. nil (and omitted) in the common uncapped case.
    let sessionsNote: String?
    /// The days the summary used (`"period"`).
    let period: AgentPeriodDays
    /// Every working set of the period's workouts (stack/band included; warm-ups never).
    let workingSetCount: Int
    /// The whole minutes trained — each workout's duration, a workout with no end counting 0.
    let trainedMinutes: Int
    /// The averages per workout, already divided and rounded by the builder.
    let averages: AgentPerWorkoutAverages
    /// The week-by-week split (`weekly` true and a period with a first and a last day); nil = absent.
    var weeks: [AgentWeekFigures]? = nil
    /// In place of `weeks` for a period with no first and last day; nil = absent.
    var weeksNote: String? = nil
    /// The second period's figures, when two periods are compared; nil = absent.
    var comparison: AgentComparisonFigures? = nil
    /// The change from the second period to the first, when two periods are compared; nil = absent.
    var change: AgentPeriodChange? = nil

    func jsonObject(unit: AgentUnit) -> [String: Any] {
        var object: [String: Any] = [
            "sessionCount": sessionCount,
            "dateSpan": ["from": from, "to": to],
            "perExerciseSessionCounts": perExerciseSessionCounts.map { $0.jsonObject(unit: unit) },
            "sessions": sessions.map { $0.jsonObject },
            "unit": unit.token,
            unit.key("totalVolume"): totalVolume,
            "volumeIsPartial": volumeIsPartial,
            "excludedSetCount": excludedSetCount,
            "period": period.jsonObject,
            "workingSetCount": workingSetCount,
            "trainedMinutes": trainedMinutes,
            "averagesPerWorkout": averages.jsonObject(unit: unit),
        ]
        if let excludedVolumeNote { object["excludedVolumeNote"] = excludedVolumeNote }
        if let sessionsNote {
            object["sessionsTruncated"] = true
            object["sessionsNote"] = sessionsNote
        }
        if let weeks { object["weeks"] = weeks.map { $0.jsonObject(unit: unit) } }
        if let weeksNote { object["weeksNote"] = weeksNote }
        if let comparison { object["comparison"] = comparison.jsonObject(unit: unit) }
        if let change { object["change"] = change.jsonObject(unit: unit) }
        return object
    }
}

/// One finished session's calendar day + its id, for the summary's session list (Build 7d).
///
/// **WHY THE ID IS CARRIED, not just the date.** A bare date answers "when did I train"; the id also
/// lets the model drill into a specific day with `get_session_detail` WITHOUT guessing. That matters most
/// for a session with NO note: `get_noted_sessions` is note-gated, so before this an un-noted session's
/// id (and therefore its detail) was unreachable by any tool — the exact gap this build closes.
/// `get_session_detail`'s own description already told the model a sessionId comes from
/// `get_training_summary`; this makes that true.
struct AgentSessionDate {
    /// Calendar day key, `yyyy-MM-dd` — the SAME format every other tool uses, so the model never sees
    /// two date shapes.
    let date: String
    let sessionId: UUID
    var jsonObject: [String: Any] { ["date": date, "sessionId": sessionId.uuidString] }
}

/// One point in a variation's time series.
struct AgentTrendPoint {
    let date: String
    let value: Double
}

/// How ONE variation moved over time on ONE metric. The metric name is echoed exactly as the caller
/// asked for it, so the model can see which question it actually got answered.
struct AgentTrend {
    let exerciseId: String
    let variationKey: String
    let metric: String
    let points: [AgentTrendPoint]
    /// The days the series used (`"period"`); nil = absent (a value built without a period).
    var period: AgentPeriodDays? = nil

    func jsonObject(unit: AgentUnit) -> [String: Any] {
        var object: [String: Any] = [
            "exerciseId": exerciseId,
            "variationKey": variationKey,
            "metric": metric,
            "unit": unit.token,
            "series": points.map { ["date": $0.date, unit.key("value"): $0.value] },
        ]
        if let period { object["period"] = period.jsonObject }
        return object
    }
}

// MARK: - Routines (Build 7b)

/// One routine as the agent sees it — a reusable workout TEMPLATE, NEVER history
/// (`docs/features/routines.md` LOCKED #6). A routine holds no logged sets, so this value carries NO
/// volume, counts, PRs, or any performance figure. It also carries no link to any past session: nothing
/// in the data records which routine a workout came from (LOCKED #9), so there is no such field to encode.
/// Both facts are stated in the tool DESCRIPTION so the model does not invent either.
///
/// `weekdays` (v14) — the weekdays the user says the routine is usually done on, as FULL day names in week order
/// ("Monday, Thursday"), never mask bits; the key is LEFT OUT for a routine with none, so a routine's output is
/// unchanged until the user names its days. A note of when it's usually done, never a schedule (routines.md RT14).
struct AgentRoutine {
    let id: UUID
    let name: String
    var weekdays: String = ""
    let entries: [AgentRoutineEntry]

    var jsonObject: [String: Any] {
        var object: [String: Any] = ["id": id.uuidString, "name": name, "entryCount": entries.count,
                                     "entries": entries.map { $0.jsonObject }]
        if !weekdays.isEmpty { object["weekdays"] = weekdays }
        return object
    }
}

/// One planned exercise + variation in a routine. `label` is the CANONICAL `VariationFormatting.entryLabel`
/// string (exercise name + resolved variation, middle-dot separated; a zero-dimension exercise like dip →
/// bare name) — the same formatter the logger, recap, and History use, so a tool never hand-rolls a
/// variation string. `exerciseId` + `variationKey` let the model bridge to the metric tools over the
/// user's LOGGED history (never the routine's — a routine has none).
struct AgentRoutineEntry {
    let id: String            // RoutineExercise.id (UUID string) — the durable target for remove_entry / reorder_entries (Family 4 B2)
    let exerciseId: String
    let variationKey: String
    let label: String

    var jsonObject: [String: Any] {
        ["id": id, "exerciseId": exerciseId, "variationKey": variationKey, "label": label]
    }
}

// MARK: - Exercise library (Build 7b)

/// One exercise in the user's FULL library — built-in OR custom, ever-logged OR never, active OR archived.
///
/// **WHY THIS TYPE EXISTS — the ABSENCE problem, the same shape as the pre-7a audio gap.** `list_exercises`
/// returns only exercises with logged sets, so an exercise the user CREATED but never trained is invisible,
/// and the agent could not tell "this exercise does not exist" from "it exists and you have never logged
/// it". The device case: three custom exercises (Barbell Row, Leg Press, Pull-up Assist Band), each with
/// zero sets, so "how's my Barbell Row going?" had nothing to answer from. This value makes every library
/// exercise visible with the facts needed to tell the four states apart:
/// - **does not exist** → absent from the list entirely;
/// - **custom, never logged** → present, `isCustom: true`, `setsLogged: 0`, `isArchived: false`;
/// - **archived** → present, `isArchived: true` (hidden from the picker, past sets still count);
/// - **built-in never used** → present, `isCustom: false`, `setsLogged: 0`.
///
/// Carries NO metrics and NO note text. `loadKind` is LOAD SEMANTICS (external | externalAdded | stack |
/// band); `loadType` (equipment) has no place here (Build 3e STANDING RULE).
struct AgentLibraryExercise {
    let exerciseId: String
    let name: String
    let isCustom: Bool
    let isArchived: Bool
    let loadKind: String
    /// How many logged sets reference this exercise id (the same reference count the app uses for the
    /// freeze/delete rules). 0 means the exercise exists but was never logged against.
    let setsLogged: Int

    var jsonObject: [String: Any] {
        ["exerciseId": exerciseId, "name": name, "isCustom": isCustom,
         "isArchived": isArchived, "loadKind": loadKind, "setsLogged": setsLogged]
    }
}

// MARK: - Personal records (Build 7c)

/// The four personal-record VALUES for ONE variation, as `docs/metrics.md` defines them: best e1RM,
/// heaviest, best volume, most reps — each per-variation, computed LIVE by `WorkoutRepository`
/// (`personalRecords`), never stored, strictly-greater.
///
/// **THREE THINGS THIS TYPE ENCODES, all LOCKED in metrics.md:**
/// 1. **Per-variation, never aggregated.** There is deliberately NO "best e1RM overall" — e1RM is never
///    summed, averaged, or compared across variations. Each value lives on its variation and nowhere else.
/// 2. **Per-load-mode applicability drives which fields are present** (a nil field is OMITTED, never
///    zeroed): `bestE1RM` only for kg loaded lifts (absent for bodyweight-added pull-up/dip, and for
///    stack/band); `heaviestLoad` (a weight) for kg modes; `heaviestStackPosition` (an ORDINAL, never a
///    weight, never unit-converted) for stack; NEITHER heaviest field for band (labels have no order);
///    `bestVolume` never for stack/band; `mostReps` for every mode.
/// 3. **VALUES ONLY — the achieving session is deliberately not carried.** A PR is a value (metrics.md);
///    the max is deterministic, but WHICH set tied for it is fetch-order-dependent inside the shared
///    `personalRecords`, and reps/heaviest tie constantly, so surfacing a date/notation would be a
///    frequently-flipping figure. Weight values are already in the display unit (converted in the
///    registry's builder); ordinals and counts are raw. See `docs/decisions.md` 2026-08-22 (Build 7c).
struct AgentVariationPRs {
    let exerciseId: String
    let name: String
    let variationKey: String
    /// LOAD SEMANTICS (external | externalAdded | stack | band) — decides which records apply. Never `loadType`.
    let loadKind: String
    /// Display-unit weight; nil = not applicable (bodyweight-added, stack, band).
    let bestE1RM: Double?
    /// Display-unit weight — the heaviest load for kg modes; nil for stack (see `heaviestStackPosition`) and band.
    let heaviestLoad: Double?
    /// The heaviest machine-stack ORDINAL (not a weight, not converted); nil unless this is a stack variation.
    let heaviestStackPosition: Int?
    /// Display-unit weight; nil for stack/band (they carry no kilograms).
    let bestVolume: Double?
    /// Most reps in a single working set (a count, never a weight); present for every variation with a set.
    let mostReps: Int?

    func jsonObject(unit: AgentUnit) -> [String: Any] {
        var records: [String: Any] = [:]
        if let bestE1RM { records[unit.key("bestE1RM")] = bestE1RM }
        if let heaviestLoad { records[unit.key("heaviestLoad")] = heaviestLoad }
        if let heaviestStackPosition { records["heaviestStackPosition"] = heaviestStackPosition }
        if let bestVolume { records[unit.key("bestVolume")] = bestVolume }
        if let mostReps { records["mostReps"] = mostReps }
        return ["exerciseId": exerciseId, "name": name, "variationKey": variationKey,
                "loadKind": loadKind, "unit": unit.token, "records": records]
    }
}

// MARK: - Exercise name resolution (Build 7e)

/// A confident name→exercise resolution (agent-layer LOCKED #6). `matchedVia` names the layer that
/// decided it (exact | soundex | levenshtein) — carried so the model (and a diagnostic) can see how the
/// name resolved. `isArchived` is surfaced so the answer can say an exercise is archived (hidden from the
/// picker) yet still has counted history.
///
/// `dimensions` (Issue 1 steps 2–3, 2026-10-04) — the exercise's variation dimensions, so Coach knows what to ASK
/// before logging or adding it (an empty list = no variations, e.g. dip). Before this the model learned a dimension
/// existed only by being refused.
struct AgentExerciseMatch {
    let exerciseId: String
    let name: String
    let isArchived: Bool
    let matchedVia: String
    let dimensions: [AgentExerciseDimension]

    var jsonObject: [String: Any] {
        ["exerciseId": exerciseId, "name": name, "isArchived": isArchived, "matchedVia": matchedVia,
         "dimensions": dimensions.map(\.jsonObject)]
    }
}

/// One variation dimension as Coach sees it: its KEY (structured — for building log_set's variationKey / add_entry's
/// attributes), its display LABEL and its OPTIONS (display names — the copy the model relays when it asks). The same
/// {key, label, options} shape as log_set's refusal `dimensions` field.
///
/// DELIBERATELY carries NO default (LOCKED design D2, 2026-10-02): if Coach could see the default it might pick it
/// instead of asking — the silent fill every agent write path now refuses. There is no field for it, so it cannot leak.
struct AgentExerciseDimension {
    let key: String
    let label: String
    let options: [String]

    init(_ dimension: Dimension) {
        key = dimension.key
        label = dimension.label
        options = dimension.options   // `defaultValue` is intentionally NOT copied
    }

    var jsonObject: [String: Any] {
        ["key": key, "label": label, "options": options]
    }
}

/// One candidate in an AMBIGUOUS resolution — the model must ASK which, never pick (LOCKED #6).
struct AgentExerciseCandidate {
    let exerciseId: String
    let name: String
    let isArchived: Bool

    var jsonObject: [String: Any] {
        ["exerciseId": exerciseId, "name": name, "isArchived": isArchived]
    }
}

// MARK: - Settings (Build 7c)

/// The user-facing settings that shape the agent's OWN output — deliberately narrow. `displayUnit` is
/// every weight figure's unit; `barWeightKg` is the bar weight named in the logger's static "enter total
/// incl. the bar" reminder (reported so a user can ask "why does it say enter total incl. the bar?"; the
/// app does no per-side plate math). NOTHING security-adjacent is here: no app-lock
/// state, no backup toggles, and — never — the debug API-key presence. See `docs/decisions.md` 2026-08-22.
struct AgentSettings {
    /// "kg" | "lbs".
    let displayUnit: String
    /// The bar weight, ALREADY in the display unit (converted in the registry's builder).
    let barWeight: Double

    func jsonObject(unit: AgentUnit) -> [String: Any] {
        ["displayUnit": displayUnit, "unit": unit.token, unit.key("barWeight"): barWeight]
    }
}
