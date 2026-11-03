import SwiftUI

/// THE one way a session title's exercise line is drawn on ONE line (docs/features/history.md HI7) — `SessionRow` (the
/// History list and Today's "Earlier"), Today's "Last Workout" card and its active and stale cards — so Home and
/// History stay identical.
///
/// The text is `SessionFormatting.exerciseTitle`'s, unchanged. When the title is capped, it is drawn in two pieces
/// (`SessionFormatting.exerciseTitleParts`): the names, which shorten with "…" when the line is too narrow, and the cap
/// marker "· +N more", which is NEVER cut off — so a third exercise never vanishes from view. VoiceOver reads the whole
/// title, with the count, as one static text. Callers set the font and colour; the line limit is set here.
struct SessionTitleLine: View {
    let entries: [String]

    var body: some View {
        let parts = SessionFormatting.exerciseTitleParts(entries)
        if let more = parts.more {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(parts.names)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Text(" " + more)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                    .layoutPriority(1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(SessionFormatting.exerciseTitle(entries))
            .accessibilityAddTraits(.isStaticText)
        } else {
            Text(parts.names)
                .lineLimit(1)
        }
    }
}
