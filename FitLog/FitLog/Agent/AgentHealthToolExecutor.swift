import Foundation
import SwiftData

/// Coach's Health tool family (feature "coach-health-readiness"; agent-layer A49, "Health tools"), behind the loop's
/// `ToolExecutor` seam and NOT part of `AgentToolRegistry`. `AgentLoop.live` adds it to the composite only when it is
/// given a Health seam.
///
/// - **Schemas by consent, decided once at construction.** Health consent not granted → exactly
///   `request_health_access`; granted → exactly `get_readiness` and `get_readiness_history`. Never all three.
/// - **The gate at the call.** `get_readiness` and `get_readiness_history` check the Health consent again when they
///   run, whatever the schemas carried: without it they read nothing — not the readiness source, not the store — and
///   answer the gate's sentence.
/// - **`request_health_access`** records at most one ask per turn on the Health seam, and only when Apple Health is
///   connected (or still loading); otherwise it says why Coach can't read Health.
/// - **For now** `get_readiness` answers why there is nothing to read and `get_readiness_history` that there is no
///   record: neither returns a figure yet.
@MainActor
struct AgentHealthToolExecutor: ToolExecutor {
    private let consent: AgentConsentStore
    private let seam: AgentHealthSeam
    private let context: ModelContext
    /// Decided at construction from the Health consent (a `nonisolated let`, so it satisfies the protocol's
    /// `schemas` requirement as `CompositeToolExecutor`'s does).
    nonisolated let schemas: [LLMToolSchema]

    init(consent: AgentConsentStore, seam: AgentHealthSeam, context: ModelContext) {
        self.consent = consent
        self.seam = seam
        self.context = context
        self.schemas = AgentHealthSchemas.schemas(healthGranted: consent.isGranted(.health))
    }

    /// True for the family's three names, whichever the schemas carry (the composite routes by it).
    nonisolated func handles(_ name: String) -> Bool { AgentHealthSchemas.allNames.contains(name) }

    func execute(name: String, argumentsJSON: String) async throws -> String {
        switch name {
        case AgentHealthSchemas.requestHealthAccessName:
            return requestHealthAccess()
        case AgentHealthSchemas.getReadinessName:
            guard consent.isGranted(.health) else { return Self.gated }
            return readiness()
        case AgentHealthSchemas.getReadinessHistoryName:
            guard consent.isGranted(.health) else { return Self.gated }
            return AgentHealthResult.empty(AgentHealthWords.noRecord)
        default:
            return AgentHealthResult.error("unknown health tool '\(name)'")
        }
    }

    /// A figure tool called without the Health consent: no read, the gate's sentence.
    private static var gated: String { AgentHealthResult.unavailable(AgentHealthWords.askingForPermission) }

    /// request_health_access, by the source's access state. An ask is recorded only while Apple Health is connected
    /// or loading, and only if this turn has none yet.
    private func requestHealthAccess() -> String {
        switch seam.readiness.accessState {
        case .unavailable:
            return AgentHealthResult.unavailable(AgentHealthWords.unavailable)
        case .notConnected:
            return AgentHealthResult.unavailable(AgentHealthWords.notConnected)
        case .accessOff:
            return AgentHealthResult.unavailable(HealthCopy.accessOffGuidance)
        case .loading, .connected:
            if seam.accessAsks == 0 { seam.recordAccessAsk() }
            return AgentHealthResult.unavailable(AgentHealthWords.askingForPermission)
        }
    }

    /// get_readiness with the consent granted. It reads only the access state and returns no figure yet.
    private func readiness() -> String {
        switch seam.readiness.accessState {
        case .unavailable:
            return AgentHealthResult.unavailable(AgentHealthWords.unavailable)
        case .accessOff:
            return AgentHealthResult.unavailable(HealthCopy.accessOffGuidance)
        case .notConnected, .loading, .connected:
            return AgentHealthResult.unavailable(AgentHealthWords.notConnected)
        }
    }
}
