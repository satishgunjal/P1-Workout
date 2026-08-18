import SwiftUI

/// Renders the model's markdown answer (Phase 5.1 Build J). SwiftUI's native `Text` /
/// `AttributedString(markdown:)` renders INLINE markdown (bold, italic, code, links) but NOT block
/// elements — headings (`#`) and list bullets (`-`) would otherwise show as literal syntax. So this
/// splits the text into blocks line-by-line (headings / bullets / paragraphs) and renders each,
/// delegating the inline formatting WITHIN a block to native attributed-string markdown. No third-party
/// dependency. The block classifier is a pure function (`MarkdownRendering.blocks`) so it is unit-tested.
/// `nonisolated`: pure value logic (no actor state), so its `Block` `Equatable` conformance is usable
/// from the nonisolated test context (module-wide MainActor isolation would otherwise isolate it).
nonisolated enum MarkdownRendering {

    enum Block: Equatable {
        case heading(level: Int, text: String)   // `#`…`###`, hashes stripped
        case bullet(text: String)                // `-`/`*`/`+`/`•` list item
        case paragraph(text: String)
        case blank
    }

    /// Classify each line into a block. `text` keeps the INLINE markdown (e.g. `**bold**`) for the view
    /// to render; only the block markers (`#`, `- `) are stripped.
    static func blocks(_ markdown: String) -> [Block] {
        markdown.components(separatedBy: "\n").map { rawLine in
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { return .blank }

            // Heading: 1–3 leading '#', then a space.
            if let hashes = line.range(of: #"^#{1,3}\s+"#, options: .regularExpression) {
                let level = line.distance(from: line.startIndex, to: line[hashes].firstIndex(where: { $0 != "#" }) ?? line.startIndex)
                return .heading(level: max(1, level), text: String(line[hashes.upperBound...]))
            }
            // Bullet: '-', '*', '+', or '•' then a space.
            if let marker = line.range(of: #"^([-*+•])\s+"#, options: .regularExpression) {
                return .bullet(text: String(line[marker.upperBound...]))
            }
            return .paragraph(text: line)
        }
    }

    /// Inline markdown → AttributedString (bold/italic/code), inline-only so block markers are never
    /// re-interpreted. Falls back to the raw string if it does not parse — never throws, never crashes.
    static func inline(_ string: String) -> AttributedString {
        (try? AttributedString(
            markdown: string,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)))
        ?? AttributedString(string)
    }
}

/// The SwiftUI view: renders `MarkdownRendering.blocks` as headings, bullets, and paragraphs.
struct MarkdownText: View {
    let markdown: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(MarkdownRendering.blocks(markdown).enumerated()), id: \.offset) { _, block in
                switch block {
                case .heading(let level, let text):
                    Text(MarkdownRendering.inline(text))
                        .font(level <= 1 ? .headline : .subheadline.weight(.bold))
                case .bullet(let text):
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("•").font(.subheadline).foregroundStyle(.secondary)
                        Text(MarkdownRendering.inline(text)).font(.subheadline)
                    }
                case .paragraph(let text):
                    Text(MarkdownRendering.inline(text)).font(.subheadline)
                case .blank:
                    Color.clear.frame(height: 2)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }
}
