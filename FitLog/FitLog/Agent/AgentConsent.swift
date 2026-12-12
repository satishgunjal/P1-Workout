import Foundation

/// Consent gate (component #7, Phase 5.1 Build F). The agent is cloud-only, so before ANY workout
/// data leaves the device the user must have opted in. This build ships the store, the check, and the
/// enforcement in the loop — NOT the consent SCREEN (later build).
///
/// Design notes:
/// - **Named scopes.** Consent is per NAMED scope, not one global flag. Exactly one scope ships now —
///   `workout`. The `health` scope (Apple Health data, a different sensitivity class with its own App
///   Store rules) arrives in 5.4 and slots in as a new enum case + a `currentVersion`/`dataSummary`
///   line, needing NO retrofit of the store, the protocol, or the loop.
/// - **Versioned.** Each decision records the consent VERSION it was made against. If what we send for
///   a scope changes materially later, we bump that scope's `currentVersion`; an OLD stored consent no
///   longer satisfies the gate (the user is re-asked) — old consent never silently covers new data.
/// - **Device preference, not user data.** Persisted in UserDefaults, NOT SwiftData: it describes this
///   device's setting, is not part of the training history, and must not touch the schema (stays v11)
///   or appear in backups.
/// - **Never assumed, never auto-granted.** Nothing here grants on the user's behalf; a scope with no
///   stored record is NOT granted. Granting happens only through an explicit `setDecision(...)` call
///   driven by a real user action (the future consent screen).

/// A named consent scope. One per sensitivity class of data that can leave the device.
enum AgentConsentScope: String, CaseIterable {
    /// Sending workout data — sets, notes, dates — to the cloud provider.
    case workout
    // case health   // 5.4 — Apple Health data. Adds a case here + the two lines below; no other change.

    /// The CURRENT consent version for this scope. Bump when what we send for the scope changes
    /// materially, so older stored consent stops satisfying the gate.
    var currentVersion: Int {
        switch self {
        case .workout: return 1
        }
    }

    /// Plain wording of what leaves the device for this scope (for the future consent screen, #7).
    var dataSummary: String {
        switch self {
        case .workout: return "your workouts — the sets, notes, and dates you have logged"
        }
    }
}

/// One persisted consent decision for a scope. Codable so the UserDefaults store round-trips it whole
/// (and so adding a field later does not fan out into per-key plumbing).
struct AgentConsentRecord: Codable, Equatable {
    /// The scope this decision is about (`AgentConsentScope.rawValue`).
    let scope: String
    /// Whether the user GRANTED (true) or explicitly DECLINED (false). Absence of a record ≠ declined
    /// in storage terms, but the gate treats both "no record" and "granted:false" as not-consented.
    let granted: Bool
    /// When the decision was made.
    let decidedAt: Date
    /// The consent version in effect when the decision was made.
    let version: Int
}

/// The consent store seam. Behind a protocol so tests inject an in-memory implementation and never
/// read real UserDefaults.
protocol AgentConsentStore {
    /// The stored decision for a scope, or nil if the user has never decided.
    func record(for scope: AgentConsentScope) -> AgentConsentRecord?
    /// Persist a decision for a scope at a given version (stamped with the store's clock). Only ever
    /// called from an explicit user action — never to auto-grant.
    func setDecision(granted: Bool, scope: AgentConsentScope, version: Int)
}

extension AgentConsentStore {
    /// The gate: a scope is consented ONLY when there is a record, it is granted, and its version is at
    /// least the scope's current version. An older-version grant does NOT satisfy the current version.
    func isGranted(_ scope: AgentConsentScope) -> Bool {
        guard let record = record(for: scope), record.granted, record.version >= scope.currentVersion else {
            return false
        }
        return true
    }

    /// Convenience: record a grant/decline at the scope's CURRENT version.
    func setDecision(granted: Bool, scope: AgentConsentScope) {
        setDecision(granted: granted, scope: scope, version: scope.currentVersion)
    }
}

/// The shipping store — persists each scope's decision as a JSON blob in UserDefaults. A device
/// preference, not user data (see file header). Never touches SwiftData; never appears in backups.
///
/// **One record per provider** (feature "coach-claude-provider", decision 11). Every read and every write goes to the
/// record of the provider chosen AT THAT MOMENT, read from `choice` each time: OpenAI's under
/// `fitlog.agent.consent.<scope>` — the key used before there was a second provider, so a grant stored then keeps
/// counting, for OpenAI only — and Anthropic's under `fitlog.agent.consent.<scope>.anthropic`. A grant or a decline for
/// one provider never changes the other's record, so the gate (A10) checks the chosen provider's record.
struct UserDefaultsAgentConsentStore: AgentConsentStore {
    private let defaults: UserDefaults
    private let choice: AIProviderChoiceStore
    private let now: () -> Date

    /// `choice` nil = the app's store (`AIProviderChoiceSource.live`), resolved in the body: a default argument
    /// reading it would warn under the main-actor default isolation.
    init(defaults: UserDefaults = .standard, choice: AIProviderChoiceStore? = nil,
         now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.choice = choice ?? AIProviderChoiceSource.live
        self.now = now
    }

    /// The key of `scope`'s record for the provider chosen now.
    private func key(_ scope: AgentConsentScope) -> String {
        let base = "fitlog.agent.consent.\(scope.rawValue)"
        switch choice.provider {
        case .openAI: return base
        case .anthropic: return base + ".anthropic"
        }
    }

    func record(for scope: AgentConsentScope) -> AgentConsentRecord? {
        guard let data = defaults.data(forKey: key(scope)) else { return nil }
        return try? JSONDecoder().decode(AgentConsentRecord.self, from: data)
    }

    func setDecision(granted: Bool, scope: AgentConsentScope, version: Int) {
        let record = AgentConsentRecord(scope: scope.rawValue, granted: granted, decidedAt: now(), version: version)
        guard let data = try? JSONEncoder().encode(record) else { return }
        defaults.set(data, forKey: key(scope))
    }
}

/// The consent prompt's sentence, by provider (decision 13): it names where the data goes. PURE.
nonisolated enum AgentConsentPrompt {
    static func sentence(for provider: AIProvider) -> String {
        switch provider {
        case .openAI:
            return "To answer, Coach sends your logged sets, notes, and dates to the OpenAI API. Nothing is sent until you allow it."
        case .anthropic:
            return "To answer, Coach sends your logged sets, notes, and dates to Anthropic's Claude API. Nothing is sent until you allow it."
        }
    }
}

/// In-memory store for tests (and the not-yet-decided default). NOT granted until `setDecision` runs.
final class InMemoryAgentConsentStore: AgentConsentStore, @unchecked Sendable {
    private var records: [String: AgentConsentRecord] = [:]
    private let now: () -> Date

    init(now: @escaping () -> Date = Date.init) { self.now = now }

    func record(for scope: AgentConsentScope) -> AgentConsentRecord? { records[scope.rawValue] }

    func setDecision(granted: Bool, scope: AgentConsentScope, version: Int) {
        records[scope.rawValue] = AgentConsentRecord(
            scope: scope.rawValue, granted: granted, decidedAt: now(), version: version)
    }
}
