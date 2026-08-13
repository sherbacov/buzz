import SwiftUI
import UIKit

/// A compact Markdown renderer for chat messages. SwiftUI's `AttributedString`
/// handles inline spans (bold, italic, `code`, links); this adds the block
/// elements a Markdown conversation needs: fenced code blocks, headings, lists,
/// and block quotes.
struct MarkdownText: View {
    let text: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Self.parse(text)) { block in
                view(for: block)
            }
        }
    }

    @ViewBuilder private func view(for block: Block) -> some View {
        switch block.kind {
        case .paragraph(let s):
            inline(s)
        case .heading(let level, let s):
            inline(s).font(headingFont(level)).fontWeight(.semibold)
        case .bullet(let s):
            HStack(alignment: .top, spacing: 6) {
                Text("•").foregroundStyle(.secondary)
                inline(s)
            }
        case .ordered(let num, let s):
            HStack(alignment: .top, spacing: 6) {
                Text("\(num).").foregroundStyle(.secondary).monospacedDigit()
                inline(s)
            }
        case .quote(let s):
            HStack(spacing: 8) {
                Rectangle().fill(Color.secondary.opacity(0.4)).frame(width: 3)
                inline(s).foregroundStyle(.secondary)
            }
        case .code(let code):
            ScrollView(.horizontal, showsIndicators: false) {
                Text(code)
                    .font(.system(.footnote, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(uiColor: .secondarySystemBackground)))
        case .table(let header, let rows):
            ScrollView(.horizontal, showsIndicators: false) {
                Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 6) {
                    GridRow {
                        ForEach(Array(header.enumerated()), id: \.offset) { _, cell in
                            inline(cell).fontWeight(.semibold)
                        }
                    }
                    Divider()
                    ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                        GridRow {
                            ForEach(Array(row.enumerated()), id: \.offset) { _, cell in
                                inline(cell)
                            }
                        }
                    }
                }
                .padding(10)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color(uiColor: .secondarySystemBackground)))
        }
    }

    /// Inline Markdown (bold/italic/code/links) for one line of text, with
    /// `@mentions` highlighted.
    private func inline(_ s: String) -> Text {
        var attributed = (try? AttributedString(
            markdown: s,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(s)
        Self.highlightMentions(&attributed)
        return Text(attributed)
    }

    /// Color `@name` mentions in the accent color.
    static func highlightMentions(_ attr: inout AttributedString) {
        let plain = String(attr.characters)
        guard let regex = try? Regex("@[\\p{L}0-9_\\-]+") else { return }
        for match in plain.matches(of: regex) {
            let lower = plain.distance(from: plain.startIndex, to: match.range.lowerBound)
            let upper = plain.distance(from: plain.startIndex, to: match.range.upperBound)
            let a = attr.index(attr.startIndex, offsetByCharacters: lower)
            let b = attr.index(attr.startIndex, offsetByCharacters: upper)
            attr[a..<b].foregroundColor = .accentColor
            attr[a..<b].font = .body.weight(.semibold)
        }
    }

    private func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: return .title2
        case 2: return .title3
        default: return .headline
        }
    }

    // MARK: - Parsing

    struct Block: Identifiable {
        let id: Int
        let kind: Kind
        enum Kind {
            case paragraph(String)
            case heading(Int, String)
            case bullet(String)
            case ordered(String, String)
            case quote(String)
            case code(String)
            case table([String], [[String]])
        }
    }

    /// Split a table row `| a | b |` into trimmed cells.
    private static func cells(_ line: String) -> [String] {
        var s = line.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("|") { s.removeFirst() }
        if s.hasSuffix("|") { s.removeLast() }
        return s.components(separatedBy: "|").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    /// A `| --- | :--: |` alignment/separator row.
    private static func isTableSeparator(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        guard t.contains("-"), t.contains("|") else { return false }
        return t.range(of: "^\\|?\\s*:?-+:?\\s*(\\|\\s*:?-+:?\\s*)*\\|?$", options: .regularExpression) != nil
    }

    static func parse(_ text: String) -> [Block] {
        var blocks: [Block] = []
        var next = 0
        func add(_ kind: Block.Kind) { blocks.append(Block(id: next, kind: kind)); next += 1 }

        let lines = text.components(separatedBy: "\n")
        var i = 0
        while i < lines.count {
            let line = lines[i]
            let trimmed = line.trimmingCharacters(in: .whitespaces)

            if trimmed.hasPrefix("```") {
                // Fenced code block: collect until the closing fence.
                var code: [String] = []
                i += 1
                while i < lines.count, !lines[i].trimmingCharacters(in: .whitespaces).hasPrefix("```") {
                    code.append(lines[i]); i += 1
                }
                i += 1 // skip closing fence
                add(.code(code.joined(separator: "\n")))
                continue
            }

            if trimmed.isEmpty {
                i += 1
                continue
            }

            // Table: a `|`-row immediately followed by a `|---|` separator.
            if trimmed.contains("|"), i + 1 < lines.count, isTableSeparator(lines[i + 1]) {
                let header = cells(trimmed)
                i += 2
                var rows: [[String]] = []
                while i < lines.count {
                    let row = lines[i].trimmingCharacters(in: .whitespaces)
                    guard row.contains("|"), !row.isEmpty else { break }
                    rows.append(cells(row))
                    i += 1
                }
                add(.table(header, rows))
                continue
            }

            if let hashes = trimmed.range(of: "^#{1,6}\\s", options: .regularExpression) {
                let level = trimmed.distance(from: trimmed.startIndex, to: hashes.upperBound) - 1
                add(.heading(level, String(trimmed[hashes.upperBound...])))
            } else if trimmed.hasPrefix("> ") {
                add(.quote(String(trimmed.dropFirst(2))))
            } else if trimmed.hasPrefix("- ") || trimmed.hasPrefix("* ") {
                add(.bullet(String(trimmed.dropFirst(2))))
            } else if let m = trimmed.range(of: "^\\d+\\.\\s", options: .regularExpression) {
                let num = trimmed[trimmed.startIndex..<m.upperBound].filter(\.isNumber)
                add(.ordered(num, String(trimmed[m.upperBound...])))
            } else {
                add(.paragraph(trimmed))
            }
            i += 1
        }
        return blocks
    }
}
