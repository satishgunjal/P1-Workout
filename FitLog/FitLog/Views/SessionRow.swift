import SwiftUI
import SwiftData

/// Shared session summary row used by both History's session list and Home's "Earlier" list.
/// Callers are responsible for horizontal inset (add .padding(.horizontal) at the call site
/// if the parent scroll view has no outer horizontal padding, as in HistoryView).
struct SessionRow: View {
    let session: WorkoutSession

    @Environment(\.modelContext) private var modelContext
    @AppStorage(UserDefaultsKeys.displayUnit) private var displayUnit = "lbs"

    private var repo: WorkoutRepository { WorkoutRepository(context: modelContext) }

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
        SessionFormatting.dateLabel(session.startedAt)
    }

    /// The title's exercise entries (HI7), drawn by `SessionTitleLine`.
    private var exerciseEntries: [String] {
        (try? repo.exerciseNames(sessionID: session.id)) ?? []
    }

    private var statLine: String {
        Self.statLineText(workingSetCount: (try? repo.workingSetCount(sessionID: session.id)) ?? 0,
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
