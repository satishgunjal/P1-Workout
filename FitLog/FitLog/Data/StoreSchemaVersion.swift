import Foundation

/// The CURRENT SwiftData STORE schema version — the single source of truth in code for
/// "what schema shape the live store has". Kept in lockstep with `fitLogModels` and the
/// version history documented in `FitLogSchema.swift`: bump this by one in the SAME change
/// that adds/removes a `@Model` field or model (v8 → v9 → …).
///
/// This is DISTINCT from the backup PAYLOAD format version
/// (`BackupService.currentFormatVersion`, currently `"4.0"`). The store schema versions the
/// on-disk SwiftData store; the payload format versions the exported backup container.
///
/// The backup export stamps this value into the payload (`storeSchemaVersion`) as INFORMATIONAL
/// metadata only — restore reads and logs it but never gates on it. Read from here rather than
/// hardcoding a literal at the call site, so there is one place to bump.
///
/// NOTE: this constant lives in its own file (not `FitLogSchema.swift`) deliberately — the
/// schema-guard edit interlock locks `FitLogSchema.swift`/`Models/*.swift`, and stamping a
/// version number is not itself a schema change. It stays adjacent to the schema in `Data/`.
let fitLogStoreSchemaVersion = 14
