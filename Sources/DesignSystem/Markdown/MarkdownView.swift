import SwiftUI

/// Renders a MarkdownDocument with studio typography. Text is selectable; links open http(s) only.
public struct MarkdownView: View {
    public var markdown: String
    public var baseFontSize: CGFloat

    @Environment(\.studioPalette) private var palette
    @Environment(\.openURL) private var openURL

    public init(_ markdown: String, baseFontSize: CGFloat = 13) {
        self.markdown = markdown
        self.baseFontSize = baseFontSize
    }

    public var body: some View {
        let document = MarkdownDocument.parse(markdown)
        VStack(alignment: .leading, spacing: 10) {
            ForEach(Array(document.blocks.enumerated()), id: \.offset) { _, block in
                blockView(block)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    @ViewBuilder
    private func blockView(_ block: MarkdownDocument.Block) -> some View {
        switch block {
        case .heading(let level, let text):
            inlineText(text)
                .font(headingFont(level))
                .foregroundStyle(palette.textPrimary)
                .padding(.top, level == 1 ? 4 : 2)

        case .paragraph(let text):
            inlineText(text)
                .font(.system(size: baseFontSize))
                .foregroundStyle(palette.textPrimary)
                .lineSpacing(3)

        case .bulletedList(let items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                    HStack(alignment: .top, spacing: 8) {
                        Text("•")
                            .font(.system(size: baseFontSize))
                            .foregroundStyle(palette.textSecondary)
                        inlineText(item)
                            .font(.system(size: baseFontSize))
                            .foregroundStyle(palette.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(.leading, 2)

        case .numberedList(let items):
            VStack(alignment: .leading, spacing: 4) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    HStack(alignment: .top, spacing: 8) {
                        Text("\(index + 1).")
                            .font(.system(size: baseFontSize).monospacedDigit())
                            .foregroundStyle(palette.textSecondary)
                            .frame(width: 22, alignment: .trailing)
                        inlineText(item)
                            .font(.system(size: baseFontSize))
                            .foregroundStyle(palette.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }

        case .codeBlock(_, let code):
            VStack(alignment: .leading, spacing: 6) {
                ScrollView(.horizontal, showsIndicators: false) {
                    Text(code.isEmpty ? " " : code)
                        .font(StudioType.mono)
                        .foregroundStyle(palette.textPrimary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                HStack {
                    Spacer(minLength: 0)
                    Button("Copy") {
                        CopyPasteboard.copy(code)
                    }
                    .buttonStyle(.plain)
                    .font(StudioType.caption)
                    .foregroundStyle(palette.textTertiary)
                }
            }
            .padding(10)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(palette.bgBase.opacity(0.85))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(palette.border, lineWidth: 0.5)
            )

        case .blockQuote(let lines):
            HStack(alignment: .top, spacing: 10) {
                RoundedRectangle(cornerRadius: 1)
                    .fill(palette.accent.opacity(0.7))
                    .frame(width: 2)
                inlineText(lines.joined(separator: "\n"))
                    .font(.system(size: baseFontSize).italic())
                    .foregroundStyle(palette.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 2)

        case .thematicBreak:
            Rectangle()
                .fill(palette.border)
                .frame(height: 1)
                .padding(.vertical, 6)

        case .table(let headers, let alignments, let rows):
            markdownTable(headers: headers, alignments: alignments, rows: rows)
        }
    }

    @ViewBuilder
    private func markdownTable(
        headers: [String],
        alignments: [MarkdownDocument.TableAlignment],
        rows: [[String]]
    ) -> some View {
        let columnCount = max(headers.count, 1)
        ScrollView(.horizontal, showsIndicators: true) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 0) {
                    ForEach(0..<columnCount, id: \.self) { column in
                        tableCell(
                            text: column < headers.count ? headers[column] : "",
                            alignment: alignment(at: column, in: alignments),
                            isHeader: true
                        )
                    }
                }
                .background(palette.bgElevated.opacity(0.9))

                Rectangle().fill(palette.border).frame(height: 0.5)

                ForEach(Array(rows.enumerated()), id: \.offset) { rowIndex, row in
                    HStack(spacing: 0) {
                        ForEach(0..<columnCount, id: \.self) { column in
                            tableCell(
                                text: column < row.count ? row[column] : "",
                                alignment: alignment(at: column, in: alignments),
                                isHeader: false
                            )
                        }
                    }
                    if rowIndex < rows.count - 1 {
                        Rectangle().fill(palette.border.opacity(0.55)).frame(height: 0.5)
                    }
                }
            }
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(palette.border, lineWidth: 0.5)
            )
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
    }

    private func tableCell(
        text: String,
        alignment: MarkdownDocument.TableAlignment,
        isHeader: Bool
    ) -> some View {
        inlineText(text)
            .font(.system(size: baseFontSize - (isHeader ? 0 : 0), weight: isHeader ? .semibold : .regular))
            .foregroundStyle(palette.textPrimary)
            .multilineTextAlignment(textAlignment(alignment))
            .frame(minWidth: 88, maxWidth: 280, alignment: frameAlignment(alignment))
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .textSelection(.enabled)
    }

    private func alignment(
        at index: Int,
        in alignments: [MarkdownDocument.TableAlignment]
    ) -> MarkdownDocument.TableAlignment {
        guard index < alignments.count else { return .left }
        return alignments[index]
    }

    private func textAlignment(_ alignment: MarkdownDocument.TableAlignment) -> TextAlignment {
        switch alignment {
        case .left: return .leading
        case .center: return .center
        case .right: return .trailing
        }
    }

    private func frameAlignment(_ alignment: MarkdownDocument.TableAlignment) -> Alignment {
        switch alignment {
        case .left: return .leading
        case .center: return .center
        case .right: return .trailing
        }
    }

    private func headingFont(_ level: Int) -> Font {
        switch level {
        case 1: return .system(size: baseFontSize + 6, weight: .semibold)
        case 2: return .system(size: baseFontSize + 4, weight: .semibold)
        case 3: return .system(size: baseFontSize + 2, weight: .semibold)
        case 4: return .system(size: baseFontSize + 1, weight: .semibold)
        case 5: return .system(size: baseFontSize, weight: .semibold)
        default: return .system(size: max(baseFontSize - 1, 11), weight: .semibold)
        }
    }

    private func inlineText(_ markdown: String) -> Text {
        let attributed = Self.makeAttributedString(markdown, baseSize: baseFontSize, palette: palette)
        return Text(attributed)
    }

    public static func makeAttributedString(
        _ markdown: String,
        baseSize: CGFloat,
        palette: StudioPalette
    ) -> AttributedString {
        var options = AttributedString.MarkdownParsingOptions()
        options.interpretedSyntax = .inlineOnlyPreservingWhitespace
        options.failurePolicy = .returnPartiallyParsedIfPossible

        let base: AttributedString
        if let parsed = try? AttributedString(
            markdown: markdown,
            options: options,
            baseURL: nil
        ) {
            base = parsed
        } else {
            base = AttributedString(markdown)
        }

        var result = base
        result.font = .system(size: baseSize)
        result.foregroundColor = palette.textPrimary

        for run in result.runs {
            let range = run.range
            if run.inlinePresentationIntent?.contains(.code) == true {
                result[range].font = .system(size: max(baseSize - 1, 10), design: .monospaced)
                result[range].backgroundColor = palette.bgBase.opacity(0.9)
            }
            if let link = run.link {
                if Self.isSafeURL(link) {
                    result[range].foregroundColor = palette.accent
                    result[range].underlineStyle = .single
                } else {
                    result[range].link = nil
                    result[range].foregroundColor = palette.textSecondary
                }
            }
        }
        return result
    }

    public static func isSafeURL(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return scheme == "http" || scheme == "https"
    }
}

#if os(macOS)
import AppKit

enum CopyPasteboard {
    static func copy(_ string: String) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(string, forType: .string)
    }
}
#else
enum CopyPasteboard {
    static func copy(_ string: String) {}
}
#endif
