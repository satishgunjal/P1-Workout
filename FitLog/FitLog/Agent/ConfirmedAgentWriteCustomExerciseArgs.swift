import Foundation

/// Durable args for the custom-exercise "FREE" agent writes (Family 4, B3). The model supplies loadKind as
/// the enum rawValue + (label, options) dimension rows; Swift derives loadType + builds dimension keys (never
/// the model). rename/defaults target a RESOLVED custom id (via resolve_exercise).
struct CreateCustomExerciseArgs: Codable, Equatable {
    let name: String
    let loadKind: String        // enum rawValue: external | externalAdded | stack | band
    let dimensions: [CustomExerciseCreateValidator.DimRow]
    let increment: Double?      // in `displayUnit` (follow-up bg); omitted → repo default 2.5 kg
    let restSeconds: Int?       // omitted → repo default 120
    let displayUnit: String     // the user's display unit at propose — the unit `increment` is in
}
struct RenameCustomExerciseArgs: Codable, Equatable {
    let exerciseID: String      // CustomExercise.id ("custom_<uuid>"); a bundled id resolves to nil → gone
    let newName: String
}
struct SetCustomExerciseDefaultsArgs: Codable, Equatable {
    let exerciseID: String
    let increment: Double?      // in `displayUnit` (follow-up bg); nil = keep the stored increment
    let restSeconds: Int?       // nil = keep the stored rest
    let displayUnit: String     // the user's display unit at propose — the unit `increment` is in
}

/// Durable args for the custom-exercise FROZEN agent writes (Family 4, B4). All target a RESOLVED custom id
/// (via resolve_exercise); a bundled id resolves to nil → gone. set-dimensions carries (label, options) rows
/// (Swift builds the keys); set-loadKind carries the enum rawValue (Swift derives loadType). The
/// reference-count freeze is re-read LIVE at propose AND confirm — never from a model-supplied count.
struct SetCustomExerciseDimensionsArgs: Codable, Equatable {
    let exerciseID: String
    let dimensions: [CustomExerciseCreateValidator.DimRow]
}
struct SetCustomExerciseLoadKindArgs: Codable, Equatable {
    let exerciseID: String
    let loadKind: String        // enum rawValue: external | externalAdded | stack | band
}
/// Shared id-only target for delete / archive / unarchive (no other args).
struct CustomExerciseTargetArgs: Codable, Equatable {
    let exerciseID: String
}
