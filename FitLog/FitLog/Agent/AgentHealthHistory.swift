import Foundation
import SwiftData

/// `get_readiness_history`'s result (feature "coach-health-readiness"; agent-layer "Health tools") — what the Readiness
/// card showed on past days, read from the stored daily records (`ReadinessDay`, healthkit.md "The daily readiness
/// history") and redrawn with the detail screen's own functions and the Health seam's clock, calendar and locale.
///
/// - **The range.** `days` from the arguments: an integer, below 1 read as 1 and above 90 as 90; missing or not an
///   integer, 7. The records whose stored day key (`dayKey`, "yyyy-MM-dd") is on or after the key of the start of
///   today less `days − 1` days in the seam's calendar (`ReadinessRecordCoding.dayKey`) — the last `days` local days,
///   today included — newest first by day key. The key, never the stored instant `day`, decides, so a record written
///   in another time zone keeps its own day.
/// - **Read-only.** One fetch on the executor's context: no insert, no change, no save. A failed fetch is logged and
///   thrown, so the loop hands the error to the model.
/// - **The result.** No record → `empty` with "FitLog has no readiness record for those days."; otherwise `data`:
///   `days`, `daysWithRecord`, `verdictCounts` (each verdict's label, 0 included, over the listed readable verdicts),
///   `detailedRecords` and `records`, newest first — each `date` (its day key) and `weekday` (that date's own full
///   English day name, from the key alone; no `weekday` when the key does not parse), then `headline`, the verdict's
///   `reasons`, `suggestion`, `notes` and `basedOn`, `strain` (`line`, `signals`) and `restingHeartRate` ("daily" for
///   rule version 3 or below, else "asleep"). A record the coding cannot read has only `date`, `weekday` and `headline`
///   "no readable record", and counts in no verdict. The training context is never part of a past day; a day without a
///   record is not listed.
/// - **The limit.** The result never runs over the loop's tool-result limit, so the loop never cuts it: when it
///   would, the detail keys (`reasons`, `suggestion`, `notes`, `basedOn`, `strain`) are left out of the oldest records
///   first, one record at a time, until it fits. Every readable record keeps `date`, `weekday`, `headline` and
///   `restingHeartRate` (one the coding cannot read has only `date`, `weekday` and `headline`), and `daysWithRecord`
///   and `verdictCounts` stay whole. `detailedRecords` is how many of the newest records keep their detail —
///   `daysWithRecord` when everything fits.
@MainActor
enum AgentHealthHistory {
    static let defaultDays = 7
    static let minimumDays = 1
    static let maximumDays = 90
    /// The last rule version whose resting heart rate was Apple's daily value (`ReadinessRecordCoding.ruleVersion`).
    static let lastDailyRestingHeartRateVersion = 3

    /// The result, for a call that passed the consent gate.
    static func result(argumentsJSON: String, seam: AgentHealthSeam, context: ModelContext) throws -> String {
        let dayCount = days(from: argumentsJSON)
        let calendar = seam.calendar
        guard let start = calendar.date(byAdding: .day, value: -(dayCount - 1),
                                        to: calendar.startOfDay(for: seam.now())) else {
            return AgentHealthResult.empty(AgentHealthWords.noRecord)
        }
        let startKey = ReadinessRecordCoding.dayKey(for: start, calendar: calendar)
        let rows: [ReadinessDay]
        do {
            rows = try context.fetch(FetchDescriptor<ReadinessDay>(predicate: #Predicate { $0.dayKey >= startKey }))
        } catch {
            print("[FitLog] ⚠️ Coach's readiness history: the records read failed: \(error)")
            throw error
        }
        guard !rows.isEmpty else { return AgentHealthResult.empty(AgentHealthWords.noRecord) }

        let newestFirst = rows.sorted { $0.dayKey > $1.dayKey }
        var counts = Dictionary(uniqueKeysWithValues: ReadinessVerdict.allCases.map { ($0.label, 0) })
        let keyFormatter = dayKeyFormatter(format: "yyyy-MM-dd")
        let weekdayFormatter = dayKeyFormatter(format: "EEEE")
        let records: [Listed] = newestFirst.map { row -> Listed in
            var summary: [String: Any] = ["date": row.dayKey]
            if let date = keyFormatter.date(from: row.dayKey) {
                summary["weekday"] = weekdayFormatter.string(from: date)
            }
            let fields = ReadinessRecordFields(outcomeCode: row.outcomeCode, verdictCode: row.verdictCode,
                                               learningNights: row.learningNights, detailJSON: row.detailJSON)
            guard let assessment = ReadinessRecordCoding.assessment(from: fields) else {
                summary["headline"] = AgentHealthWords.noReadableRecord
                return (summary: summary, detail: [:])
            }
            if case .verdict(let verdict) = assessment.outcome { counts[verdict.label, default: 0] += 1 }
            summary["headline"] = AgentHealthReadiness.headline(assessment.outcome)
            summary["restingHeartRate"] = row.ruleVersion <= lastDailyRestingHeartRateVersion
                ? AgentHealthWords.daily : AgentHealthWords.asleep
            var detail = AgentHealthReadiness.verdictFields(assessment, locale: seam.locale)
            let strain = AgentHealthReadiness.strainLines(assessment, locale: seam.locale)
            if !strain.isEmpty {
                detail["strain"] = ["line": ReadinessVerdictCopy.strainLine, "signals": strain] as [String: Any]
            }
            return (summary: summary, detail: detail)
        }
        return fitted(records, fields: ["days": dayCount, "daysWithRecord": records.count, "verdictCounts": counts])
    }

    /// One listed record: the keys it keeps whatever the limit (`date`, `weekday`, `headline`, `restingHeartRate`) and
    /// its detail keys (`reasons`, `suggestion`, `notes`, `basedOn`, `strain`), which may be left out to fit the limit.
    private typealias Listed = (summary: [String: Any], detail: [String: Any])

    /// The `data` result with every record's summary keys and the detail keys of the newest `detailedRecords`: all of
    /// them when the result fits the loop's tool-result limit (`AgentConfiguration().toolResultCharacterLimit`, which
    /// `AgentLoop.boundedToolResult` applies), otherwise one record fewer at a time, the oldest first, until it fits.
    private static func fitted(_ records: [Listed], fields: [String: Any]) -> String {
        let limit = AgentConfiguration().toolResultCharacterLimit
        var detailed = records.count
        while true {
            var object = fields
            object["detailedRecords"] = detailed
            object["records"] = records.enumerated().map { index, record -> [String: Any] in
                index < detailed ? record.summary.merging(record.detail, uniquingKeysWith: { _, new in new })
                    : record.summary
            }
            let result = AgentHealthResult.data(object)
            if result.count <= limit || detailed == 0 { return result }
            detailed -= 1
        }
    }

    /// `days` from the call's arguments: an integer clamped to 1…90; missing, not a number, a fraction or a boolean → 7.
    static func days(from argumentsJSON: String) -> Int {
        guard let object = try? JSONSerialization.jsonObject(with: Data(argumentsJSON.utf8)) as? [String: Any],
              let number = object["days"] as? NSNumber,
              CFGetTypeID(number) != CFBooleanGetTypeID(),
              let value = Int(exactly: number.doubleValue) else {
            return defaultDays
        }
        return min(max(value, minimumDays), maximumDays)
    }

    /// A formatter for a stored day key and its weekday: Gregorian, en_US_POSIX and UTC on both the parse ("yyyy-MM-dd")
    /// and the full English day name ("EEEE", "Monday"), so a key's weekday is that date's own, whatever the device's or
    /// the seam's time zone — and whatever zone the record was written in.
    private static func dayKeyFormatter(format: String) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.dateFormat = format
        return formatter
    }
}
