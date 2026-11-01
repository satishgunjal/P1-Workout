import Foundation
import SwiftData

/// One sleep day's readiness summary (schema v13, Phase 5.4 — the daily readiness history): what the Readiness card
/// showed for that day — its outcome, verdict, flagged signals and strain signals, with the figures behind each
/// reason (docs/features/healthkit.md HK3 as amended 2026-11-01). The detail screen's "Last 7 days" strip reads it.
///
/// MEANING only — codes and figures in internal units (°C, hours, ms, bpm), redrawn at display with today's
/// `ReadinessVerdictCopy` and `ReadinessFormat`. NEVER a raw Health reading, the training context (recomputed), a score
/// or an AI analysis. Every code goes through the stable persistence table (`ReadinessRecordCodes`), never an enum's
/// raw value; an unknown stored code degrades to a neutral cell, never a crash (`ReadinessRecordCoding`).
///
/// STANDALONE — no relationships to any model. EXCLUDED from FitLog's backup (no DTO): it is in neither the export,
/// the iCloud backup nor the pre-restore safety copy; a restore's `clearAllData` and an import never touch it. It stays
/// in the iPhone's own device backup. Written ONLY by `ReadinessHistoryStore` (called from `TodayView`'s refresh), one
/// record per sleep day, upserted until 6 PM on its waking day.
@Model
final class ReadinessDay {
    /// The waking day, local "yyyy-MM-dd" (`DateFormatter.localDayKey`) — ONE record per sleep day (HK11).
    @Attribute(.unique) var dayKey: String
    /// The start of the waking day in the device's calendar — the day the sleep day is named by.
    var day: Date
    /// When this record was last written — the refresh time it describes.
    var recordedAt: Date
    /// The readiness rule version the record was worked out under (`ReadinessRecordCoding.ruleVersion`).
    var ruleVersion: Int
    /// The outcome — `ReadinessRecordCodes` (learning | waiting | verdict | notEnoughData).
    var outcomeCode: String
    /// The verdict, only when `outcomeCode` is a verdict — `ReadinessRecordCodes` (readyToTrain | takeItEasier |
    /// restToday); nil otherwise.
    var verdictCode: String?
    /// The learning progress ("N of 14 nights"), only when `outcomeCode` is learning; nil otherwise.
    var learningNights: Int?
    /// ONE JSON string (`ReadinessRecordDetail`): the flags (signal, reason, value, usual), the used, missing and
    /// learning signal codes, the short-sleep note, resting-heart-rate-not-in-yet, allInUsualRange, and the strain
    /// readings (signal, direction, mean, nights, usual). No child model (the `dimensionsJSON` pattern).
    var detailJSON: String

    init(
        dayKey: String,
        day: Date,
        recordedAt: Date,
        ruleVersion: Int,
        outcomeCode: String,
        verdictCode: String?,
        learningNights: Int?,
        detailJSON: String
    ) {
        self.dayKey = dayKey
        self.day = day
        self.recordedAt = recordedAt
        self.ruleVersion = ruleVersion
        self.outcomeCode = outcomeCode
        self.verdictCode = verdictCode
        self.learningNights = learningNights
        self.detailJSON = detailJSON
    }
}
