import Foundation

/// Custom-exercise names are UNIQUE (operator decision 2026-10-02 — docs/features/exercise-catalog.md "Exercise names
/// are unique"). This REVERSES the Family 4 B3 rule that let duplicates through: that rule only recorded that the
/// screen never checked, and its reason (the `custom_<uuid>` id is collision-proof) is about ids, not names.
///
/// A name is TAKEN when it is the same name (the app-wide `NameRule`: ignoring case, spaces and punctuation) as:
/// - one of the six BUILT-IN exercises (reserved: Bench Press, Squat, Deadlift, Overhead Press, Pull-up, Dip), or
/// - ANY other custom exercise, active OR ARCHIVED (an archived exercise's name still shows in history and is still
///   found by Coach, so it still counts).
/// A name that merely CONTAINS a built-in word ("Pull-up Assist Band") is a different exercise and is allowed.
/// Unarchiving is refused when the exercise's name is now taken — the message says to rename the other one first.
///
/// The ONE custom-exercise caller of the shared rule: Coach's create/rename/unarchive (propose + confirm re-check)
/// and the custom-exercise screen's editor + unarchive all go through here. Enforced in the APP, not the store (no
/// schema change); backup restore, the UI-test seed and direct repository calls stay unguarded, as for routines.
/// Existing duplicates are not repaired. Unit-tested by `CustomExerciseNameRuleTests`.
enum CustomExerciseNameRule {

    /// What already holds a name.
    enum Holder: Equatable {
        case builtIn(id: String, name: String)
        case custom(id: String, name: String, isArchived: Bool)

        var id: String {
            switch self { case .builtIn(let id, _), .custom(let id, _, _): return id }
        }
        var name: String {
            switch self { case .builtIn(_, let name), .custom(_, let name, _): return name }
        }
        var isBuiltIn: Bool { if case .builtIn = self { return true }; return false }
        var isArchived: Bool { if case .custom(_, _, let archived) = self { return archived }; return false }
    }

    /// Every name that counts as taken: the built-ins FIRST (so a legacy custom sharing a built-in's name reports the
    /// built-in), then every custom exercise, active and archived.
    static func holders(customs: [CustomExercise],
                        builtIns: [ExerciseDefinition] = ExerciseCatalog.bundled) -> [Holder] {
        builtIns.map { Holder.builtIn(id: $0.id, name: $0.name) }
            + customs.map { Holder.custom(id: $0.id, name: $0.name, isArchived: $0.isArchived) }
    }

    /// What — other than the exercise `excludingID` — already holds `name`, else nil. Matching is `NameRule.conflict`.
    static func clash(for name: String, excludingID: String? = nil, customs: [CustomExercise],
                      builtIns: [ExerciseDefinition] = ExerciseCatalog.bundled) -> Holder? {
        let all = holders(customs: customs, builtIns: builtIns)
        guard let hit = NameRule.conflict(for: name, excludingID: excludingID,
                                          among: all.map { NameRule.Candidate(id: $0.id, name: $0.name) })
        else { return nil }
        return all.first { $0.id == hit.id }
    }

    /// Unarchiving `exercise` would put a taken name back in the picker: what holds it now, else nil. Only an
    /// ARCHIVED exercise can clash on unarchive (unarchiving an active one changes nothing).
    static func unarchiveClash(for exercise: CustomExercise, customs: [CustomExercise],
                               builtIns: [ExerciseDefinition] = ExerciseCatalog.bundled) -> Holder? {
        guard exercise.isArchived else { return nil }
        return clash(for: exercise.name, excludingID: exercise.id, customs: customs, builtIns: builtIns)
    }

    // MARK: - The screen's decision (what the editor renders)

    enum Decision: Equatable {
        case empty                     // no letter or digit — Save disabled, no message
        case taken(Holder)             // Save disabled, `message` shown
        case available(name: String)   // the trimmed name to save

        /// Save is enabled ONLY for an available name.
        var canSave: Bool { if case .available = self { return true }; return false }
        /// The editor's inline message — only for a taken name.
        var message: String? {
            if case .taken(let h) = self { return CustomExerciseNameRule.takenMessage(h) }
            return nil
        }
    }

    /// The editor's decision. `excludingID` = the exercise being edited (nil for a new one) — REQUIRED for an edit,
    /// because the editor renames on EVERY save, even when the name is unchanged.
    static func decision(for rawName: String, excludingID: String? = nil, customs: [CustomExercise],
                         builtIns: [ExerciseDefinition] = ExerciseCatalog.bundled) -> Decision {
        let all = holders(customs: customs, builtIns: builtIns)
        switch NameRule.decision(for: rawName, excludingID: excludingID,
                                 among: all.map { NameRule.Candidate(id: $0.id, name: $0.name) }) {
        case .empty:
            return .empty
        case .available(let name):
            return .available(name: name)
        case .taken:
            guard let holder = clash(for: rawName, excludingID: excludingID, customs: customs, builtIns: builtIns)
            else { return .empty }   // unreachable: the same rule just found the clash
            return .taken(holder)
        }
    }

    // MARK: - Messages (displayed copy — the screen shows them, Coach's results carry them)

    /// The screen's inline message. Coach's refusals extend this same sentence.
    static func takenMessage(_ holder: Holder) -> String {
        switch holder {
        case .builtIn(_, let name):
            return "“\(name)” is a built-in exercise."
        case .custom(_, let name, let isArchived):
            return isArchived ? "An archived exercise is already called “\(name)”."
                              : "An exercise called “\(name)” already exists."
        }
    }

    /// Coach's create_custom_exercise refusal — returned to the model at propose, or shown on a rejected card at confirm.
    static func agentCreateTakenMessage(_ holder: Holder) -> String {
        switch holder {
        case .builtIn:
            return takenMessage(holder) + " Coach can use the built-in exercise instead of creating another."
        case .custom(_, _, let isArchived):
            return takenMessage(holder) + (isArchived
                ? " Coach can unarchive it instead of creating another."
                : " Coach can use that exercise instead of creating another.")
        }
    }

    /// Coach's rename_custom_exercise refusal (another exercise, or a built-in, has the name).
    static func agentRenameTakenMessage(_ holder: Holder) -> String {
        takenMessage(holder) + " Choose a different name."
    }

    /// Unarchive refused — never a dead end: it names what holds the name and says what to rename first.
    static func unarchiveRefusedMessage(exerciseName: String, holder: Holder) -> String {
        switch holder {
        case .builtIn(_, let name):
            return "Can't unarchive “\(exerciseName)” — “\(name)” is a built-in exercise. "
                + "Rename this exercise first, then unarchive it."
        case .custom(_, let name, let isArchived):
            return "Can't unarchive “\(exerciseName)” — another \(isArchived ? "archived " : "")exercise is called "
                + "“\(name)”. Rename that exercise first, then unarchive this one."
        }
    }
}
