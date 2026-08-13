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
        }
    }

    /// Inline Markdown (bold/italic/code/links) for one line of text.
    private func inline(_ s: String) -> Text {
        if let attributed = try? AttributedString(
            markdown: s,
            options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            return Text(attributed)
        }
        return Text(s)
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
        }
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
