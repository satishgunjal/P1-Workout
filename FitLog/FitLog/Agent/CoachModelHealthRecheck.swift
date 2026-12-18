import Foundation

/// The re-read of Apple Health after a Health answer settles (feature "coach-health-readiness", decisions 16 and
/// 24–29; coach.md "The thread", agent-layer "Health tools" and "Continuations and copy machinery").
///
/// - **When it is due** (decision 16): a TYPED turn whose `get_readiness` used today's reading at once, from memory
///   (its Health seam's `recheckBaseline`), and whose exchange joined the thread with answer text. A continuation never
///   re-reads, so the follow-up below never starts a second refresh (decision 28). A call that awaited a refresh, an
///   `unavailable` result and `get_readiness_history` mark nothing.
/// - **The re-read** (decision 24): the exchange shows "Checking Apple Health again…" under its answer, and ONE refresh
///   of the turn's readiness source runs, then the end of any refresh still running — in a task the model starts
///   after settle, never a view's; the answer never waits for it.
/// - **The compare** (decision 25): decision 15's result built again with the same seam and the model's context
///   (`AgentHealthReadiness.reread`), compared with the result the answer used, `readAt` left out. A re-read whose
///   result is `unavailable` counts as different (decision 29).
/// - **Equal** (decision 26): the line becomes "Checked again at {time} — nothing changed". No provider call, no turn,
///   nothing stored.
/// - **Different** (decision 27): the line is removed, and ONE continuation with `healthRecheckSignal` starts only when
///   `healthRecheckStartsFollowUp` holds — counted against `maxConsecutiveContinuations`, the depth not reset, since
///   no human acted. Otherwise nothing is sent.
///
/// The line is view state on the exchange, in memory only (decision 29): never stored, never rebuilt by `loadThread`.
extension CoachModel {

    /// The re-read line of one exchange.
    struct HealthRecheck: Equatable {
        /// The line as shown: `healthRecheckingLine` while the re-read runs, then the nothing-changed line.
        var line: String
        /// A typed message was sent after the exchange settled, even one that left no exchange (decision 27 b).
        /// Bookkeeping, never shown.
        var userSentSince = false
    }

    // MARK: - Words (displayed copy, approved for the feature)

    /// The line while the re-read runs.
    static let healthRecheckingLine = "Checking Apple Health again…"

    /// The line when the re-read found nothing changed; `time` is the re-read's time (`healthRecheckTime`).
    static func healthNothingChangedLine(time: String) -> String {
        "Checked again at \(time) — nothing changed"
    }

    /// The signal of the one continuation a changed re-read may start (decision 27) — a task-specific system note,
    /// never saved.
    static let healthRecheckSignal = "CONTINUATION — there is no new user message. \(AppName.full) read Apple Health again and today's readiness differs from what your last answer used. Call get_readiness, then tell the user in two or three sentences what changed and whether it changes your answer. Do not repeat what stayed the same."

    // MARK: - The decision (decision 27)

    /// PURE: does a re-read that changed today's readiness start its follow-up? Only while ALL five hold: (a) the chosen
    /// provider's Health consent is still granted; (b) the re-read's exchange is still the latest one and the user has
    /// sent nothing since; (c) no turn is running; (d) no card is pending in the latest exchange
    /// (`hasPendingCardInLatestExchange`); (e) the continuation depth is under `maxConsecutiveContinuations`.
    static func healthRecheckStartsFollowUp(healthConsentGranted: Bool, latestWithNothingSentSince: Bool,
                                            turnRunning: Bool, cardPendingInLatestExchange: Bool,
                                            continuationDepth: Int) -> Bool {
        healthConsentGranted && latestWithNothingSentSince && !turnRunning && !cardPendingInLatestExchange
            && continuationDepth < maxConsecutiveContinuations
    }

    // MARK: - Hooks the model calls

    /// Called by `settle` for every turn that joined the thread. Starts the re-read when it is due (decision 16): a
    /// typed turn (a continuation has no user text), its seam marked from memory, its exchange the one just added and
    /// with answer text. The line shows at once; the refresh runs in a task, so settle completes first.
    func startHealthRecheckIfDue(after turn: AgentTurn, seam: AgentHealthSeam?) {
        guard let seam, seam.recheckBaseline != nil, !turn.userText.isEmpty,
              let exchange = thread.last, exchange.id == turn.id, !exchange.answer.isEmpty else { return }
        let exchangeID = exchange.id
        updateExchange(exchangeID) { $0.healthRecheck = HealthRecheck(line: Self.healthRecheckingLine) }
        // Owned by this model, like `runTask`: closing the cover never ends it.
        Task { @MainActor [weak self] in
            guard let self else { return }
            let reread: [String: Any]?
            do {
                reread = try await AgentHealthReadiness.reread(seam: seam, context: self.conversationContext)
            } catch {
                // A cancelled wait read nothing: the line goes and nothing is sent.
                self.updateExchange(exchangeID) { $0.healthRecheck = nil }
                return
            }
            self.finishHealthRecheck(exchangeID, reread: reread, seam: seam)
        }
    }

    /// Called by `startTurn` for every typed message: each exchange whose re-read line shows notes that the user sent
    /// something since, so a follow-up can never talk over the newer question (decision 27 b).
    func noteTypedSendForHealthRecheck() {
        for exchange in thread where exchange.healthRecheck != nil {
            updateExchange(exchange.id) { $0.healthRecheck?.userSentSince = true }
        }
    }

    // MARK: - The end of the re-read

    /// The refresh has ended: equal → the nothing-changed line; different → the line removed, then the follow-up when
    /// the decision says so.
    private func finishHealthRecheck(_ exchangeID: UUID, reread: [String: Any]?, seam: AgentHealthSeam) {
        guard let used = seam.recheckBaseline,
              let recheck = thread.first(where: { $0.id == exchangeID })?.healthRecheck else { return }
        if AgentHealthReadiness.sameReading(used, reread) {
            let time = Self.healthRecheckTime(seam.readiness.lastRefreshed ?? seam.now(), seam: seam)
            updateExchange(exchangeID) { $0.healthRecheck?.line = Self.healthNothingChangedLine(time: time) }
            return
        }
        updateExchange(exchangeID) { $0.healthRecheck = nil }
        guard Self.healthRecheckStartsFollowUp(
            healthConsentGranted: isHealthConsentGranted,
            latestWithNothingSentSince: thread.last?.id == exchangeID && !recheck.userSentSince,
            turnRunning: phase == .running,
            cardPendingInLatestExchange: hasPendingCardInLatestExchange,
            continuationDepth: continuationDepth) else { return }
        startHealthContinuation(Self.healthRecheckSignal, afterTap: false)
    }

    /// The re-read's time as `ReadinessFormat.readAt` formats its time: the seam's locale, short time style, in the
    /// seam calendar's time zone (en_US: "7:31 AM", with a narrow no-break space before AM).
    private static func healthRecheckTime(_ date: Date, seam: AgentHealthSeam) -> String {
        let formatter = DateFormatter()
        formatter.locale = seam.locale
        formatter.timeZone = seam.calendar.timeZone
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter.string(from: date)
    }
}
