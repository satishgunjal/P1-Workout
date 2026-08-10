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
            if !exerciseList.isEmpty {
                Text(exerciseList)
                    .font(.subheadline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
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

    private var exerciseList: String {
        SessionFormatting.exerciseTitle((try? repo.exerciseNames(sessionID: session.id)) ?? [])
    }

    private var statLine: String {
        let count = (try? repo.workingSetCount(sessionID: session.id)) ?? 0
        let vol = (try? repo.sessionVolume(sessionID: session.id))
        let volText: String
        if let vol, !(vol.usedRepsOnlyFallback && vol.volumeKg == 0) {
            volText = UnitConversion.formatWeight(vol.volumeKg, unit: displayUnit)
        } else {
            volText = "—"
        }
        var parts = ["\(count) \(count == 1 ? "set" : "sets")", volText]
        if let minutes = repo.durationMinutes(for: session) { parts.append("\(minutes) min") }
        return parts.joined(separator: " · ")
    }

    /// Build 3d: note that the volume total omits stack/band sets (nil when none excluded).
    private var excludedNote: String? {
        let vol = try? repo.sessionVolume(sessionID: session.id)
        return SetFormatting.excludedVolumeNote(vol?.excludedNonKgSetCount ?? 0)
    }
}
