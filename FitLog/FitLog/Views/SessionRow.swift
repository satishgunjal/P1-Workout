import SwiftUI
import SwiftData

/// Shared session summary row used by both History's session list and Home's "Earlier" list.
/// Callers are responsible for horizontal inset (add .padding(.horizontal) at the call site
/// if the parent scroll view has no outer horizontal padding, as in HistoryView).
struct SessionRow: View {
    let session: WorkoutSession

    /// The session's sets, ALL kinds, in `orderIndex` order, through a live SwiftData query filtered by the session's id —
    /// so the row redraws on any saved insert or delete of its sets (a set added or deleted in the session detail's edit
    /// mode shows on the row at Back, with no relaunch), although an edit changes no `WorkoutSession` (HI9). A load or
    /// reps edit redraws it too: the body reads each working set's load and reps through `repo.sessionVolume`, from the
    /// same context, so Observation tracks them.
    @Query private var sets: [WorkoutSet]

    @Environment(\.modelContext) private var modelContext
    @AppStorage(UserDefaultsKeys.displayUnit) private var displayUnit = "lbs"

    private var repo: WorkoutRepository { WorkoutRepository(context: modelContext) }

    init(session: WorkoutSession) {
        self.session = session
        let sid = session.id
        _sets = Query(filter: #Predicate<WorkoutSet> { $0.sessionID == sid }, sort: \WorkoutSet.orderIndex)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(dateString)
                .font(.subheadline).fontWeight(.semibold)
                .foregroundStyle(.primary)
            if !exerciseEntries.isEmpty {
                SessionTitleLine(entries: exerciseEntries)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
            }
            Text(statLine)
                .font(.caption)
                .foregroundStyle(.secondary)
            if let note = excludedNote {
                Text(note)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding()
        .background(RoundedRectangle(cornerRadius: 12).fill(Color(.secondarySystemBackground)))
        .contentShape(Rectangle())
    }

    private var dateString: String {
        Self.dateText(for: session)
    }

    /// The row's date line — HI7's, made from the workout's day (`WorkoutDay`: its stored day, or for an unreadable
    /// one the moment's day in the phone's zone) through `SessionFormatting.dateLabel(for:)`. The clock, time zone and
    /// locale default to the device's; only a test passes others.
    static func dateText(for session: WorkoutSession, now: Date = Date(), timeZone: TimeZone = .autoupdatingCurrent,
                         locale: Locale = .autoupdatingCurrent) -> String {
        let day = WorkoutDay(session, timeZone: timeZone)
        return SessionFormatting.dateLabel(for: day, now: now, timeZone: timeZone, locale: locale)
    }

    /// The title's exercise entries (HI7), drawn by `SessionTitleLine` — the queried sets through the same rule
    /// `repo.exerciseNames` applies to the same `orderIndex`-ordered sets.
    private var exerciseEntries: [String] {
        VariationFormatting.sessionExerciseEntries(sets).map(\.label)
    }

    private var statLine: String {
        Self.statLineText(workingSetCount: sets.filter { $0.setKind == "working" }.count,
                          volume: try? repo.sessionVolume(sessionID: session.id),
                          minutes: repo.durationMinutes(for: session), displayUnit: displayUnit)
    }

    /// The row's stat line — "4 sets · 3740 lbs · 62 min" — built from the session's working-set count, its
    /// `sessionVolume` result and its minutes. The volume reads through `SetFormatting.sessionVolumeText`.
    static func statLineText(workingSetCount: Int,
                             volume: (volumeKg: Double, usedRepsOnlyFallback: Bool, excludedNonKgSetCount: Int)?,
                             minutes: Int?, displayUnit: String) -> String {
        var parts = [SetFormatting.setCountLabel(workingSetCount),
                     SetFormatting.sessionVolumeText(volume, displayUnit: displayUnit)]
        if let minutes { parts.append("\(minutes) min") }
        return parts.joined(separator: " · ")
    }

    /// Build 3d: note that the volume total omits stack/band sets (nil when none excluded).
    private var excludedNote: String? {
        let vol = try? repo.sessionVolume(sessionID: session.id)
        return SetFormatting.excludedVolumeNote(vol?.excludedNonKgSetCount ?? 0)
    }
}
