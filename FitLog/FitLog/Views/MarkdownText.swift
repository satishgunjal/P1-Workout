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
        /// A GFM pipe table (Build 8b). `header` and each row hold each cell's INLINE markdown; the
        /// delimiter row is consumed, not stored. Cells are normalised to the WIDEST row's width (see
        /// `makeTable`) — nothing is dropped. Column ALIGNMENT is deliberately IGNORED (see `blocks`).
        case table(header: [String], rows: [[String]])
        case blank
    }

    /// Classify `markdown` into blocks. Most blocks are one line, so this scans line by line — EXCEPT a
    /// table, which spans a header + a delimiter row + body rows and so needs lookahead. `text`/cells keep
    /// the INLINE markdown (e.g. `**bold**`) for the view to render; only block markers (`#`, `- `, the
    /// table pipes and delimiter row) are stripped.
    static func blocks(_ markdown: String) -> [Block] {
        let lines = markdown.components(separatedBy: "\n")
        var result: [Block] = []
        var i = 0
        while i < lines.count {
            let line = lines[i].trimmingCharacters(in: .whitespaces)

            // TABLE (Build 8b). A line with a pipe is only a table when the NEXT line is a delimiter row
            // (dashes with optional alignment colons). That delimiter is the whole test: a paragraph that
            // merely contains a `|` has no delimiter beneath it, so it stays a paragraph. Alignment colons
            // in the delimiter are accepted but IGNORED — misreading alignment would be worse than a
            // consistent left align, and the value here is the columns, not their justification.
            if line.contains("|"), i + 1 < lines.count, isTableDelimiter(lines[i + 1]) {
                let header = tableCells(line)
                var rows: [[String]] = []
                var j = i + 2
                while j < lines.count {
                    let body = lines[j].trimmingCharacters(in: .whitespaces)
                    // The table ends at the first blank line or a line with no pipe — so a heading or
                    // bullets after a blank line are classified normally, not swallowed as rows.
                    if body.isEmpty || !body.contains("|") { break }
                    rows.append(tableCells(body))
                    j += 1
                }
                result.append(makeTable(header: header, rows: rows))
                i = j
                continue
            }

            result.append(classifyLine(line))
            i += 1
        }
        return result
    }

    /// Classify a single non-table line (blank / heading / bullet / paragraph). Unchanged from Build J —
    /// factored out of the old per-line `map` so the table lookahead can sit above it without touching it.
    private static func classifyLine(_ line: String) -> Block {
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

    // MARK: - Table parsing (Build 8b)

    /// A GFM delimiter row: split into cells, and EVERY cell must be dashes with optional leading/trailing
    /// alignment colons (`---`, `:---`, `---:`, `:---:`), with at least one cell. Strictness is the point —
    /// this is what stops a plain paragraph containing a `|` from being read as a table header.
    private static func isTableDelimiter(_ raw: String) -> Bool {
        let cells = tableCells(raw)
        guard !cells.isEmpty else { return false }
        return cells.allSatisfy { $0.range(of: #"^:?-+:?$"#, options: .regularExpression) != nil }
    }

    /// Split a table row into trimmed cells. GFM leading/trailing pipes are optional, so an empty first or
    /// last cell (produced by an outer `|`) is dropped; interior empties are KEPT (a real empty cell).
    private static func tableCells(_ raw: String) -> [String] {
        var parts = raw.components(separatedBy: "|")
        if parts.first?.trimmingCharacters(in: .whitespaces).isEmpty == true { parts.removeFirst() }
        if parts.last?.trimmingCharacters(in: .whitespaces).isEmpty == true { parts.removeLast() }
        return parts.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// Normalise a table so every row has the same number of cells — the WIDTH is the widest of the header
    /// and any body row, and shorter rows (or the header) are padded with empty cells. **Nothing is ever
    /// dropped**: because the width is the maximum, no row exceeds it, so a ragged row loses no data and a
    /// malformed extra cell simply widens the table (with an empty header cell above it). Deterministic.
    private static func makeTable(header: [String], rows: [[String]]) -> Block {
        let width = max(header.count, rows.map(\.count).max() ?? 0)
        func pad(_ cells: [String]) -> [String] {
            cells.count >= width ? Array(cells.prefix(width))
                                 : cells + Array(repeating: "", count: width - cells.count)
        }
        return .table(header: pad(header), rows: rows.map(pad))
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
                case .table(let header, let rows):
                    tableView(header: header, rows: rows)
                case .blank:
                    Color.clear.frame(height: 2)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    /// Render a pipe table (Build 8b) as a `Grid`. **Narrow-screen decision: cells WRAP** — no horizontal
    /// scroll (it would fight the vertical conversation scroll) and no shrink-to-fit. Columns size to
    /// content, and the whole table is bounded by the thread's width, so a wide table degrades by wrapping
    /// long cells onto multiple lines rather than overflowing. The common case (the operator's real answer)
    /// is two narrow columns and needs none of that.
    private func tableView(header: [String], rows: [[String]]) -> some View {
        let columns = max(header.count, 1)
        return Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
            GridRow {
                ForEach(Array(header.enumerated()), id: \.offset) { _, cell in
                    Text(MarkdownRendering.inline(cell)).font(.subheadline.weight(.bold))
                }
            }
            Divider().gridCellColumns(columns)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                        Text(MarkdownRendering.inline(cell)).font(.subheadline)
                    }
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 10))
    }
}
