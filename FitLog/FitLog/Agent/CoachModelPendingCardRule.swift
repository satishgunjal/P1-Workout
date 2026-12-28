import Foundation

// Moved word for word out of `CoachModel.swift`.
extension CoachModel {

    /// THE ONE pending-card rule (Slice 3, D4) — used by the auto-continuation and the Health continuations: a confirm
    /// card still waiting in the LATEST exchange. That exchange is what the user is looking at, so its pending card is
    /// the next step. An un-actioned card on an OLDER exchange is stale: it stops counting once a newer exchange
    /// exists, so it can never halt continuations forever — the same reason the continuation's check was scoped away
    /// from the whole thread (the device stall, Part-4 fix).
    var hasPendingCardInLatestExchange: Bool {
        thread.last?.proposals.contains { $0.state == .pending } ?? false
    }
}
