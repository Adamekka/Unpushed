//
//  DiffRowView.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

/// A line before the commit on the left and after it on the right.
struct DiffRowView: View {
    /// A longer line wraps anyway, because it can get wider than the 16,384 pixels a GPU draws at once.
    private static let longestUnwrappedLine: Int = 1000

    let row: FileDiff.Row
    /// A new or deleted file has nothing to compare, so its lines get the whole width.
    let change: FileDiff.Change
    let colors: SyntaxColors?
    let wrapsLines: Bool
    let scroll: SidewaysScroll
    /// Every selectable text is an AppKit view of its own. With one on every line, scrolling through a large diff takes
    /// twice as long, so a line only gets it once the pointer was there. It keeps it, so the selection stays.
    @State private var isSelectable: Bool = false

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            switch self.change {
                case .added:
                    self.new

                case .copied, .modified, .renamed:
                    self.old
                    Divider()
                    self.new

                case .deleted:
                    self.old
            }
        }
        // Both sides are as high as the one with more text.
        .fixedSize(horizontal: false, vertical: true)
        .font(.system(size: 12, design: .monospaced))
        .onHover { isHovered in
            if isHovered {
                self.isSelectable = true
            }
        }
    }

    private var old: some View {
        self.side(
            self.row.old,
            number: self.row.old?.oldNumber,
            tokens: self.row.old?.oldNumber.flatMap { self.colors?.old[$0] },
        )
    }

    private var new: some View {
        self.side(
            self.row.new,
            number: self.row.new?.newNumber,
            tokens: self.row.new?.newNumber.flatMap { self.colors?.new[$0] },
        )
    }

    private func side(_ line: FileDiff.Line?, number: Int?, tokens: [SyntaxToken]?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(verbatim: number.map(String.init) ?? "")
                .foregroundStyle(.tertiary)
                .frame(width: 40, alignment: .trailing)
            Text(verbatim: line.map(self.sign) ?? "")
                .frame(width: 18)
                .foregroundStyle(self.color(of: line))
            if self.wrapsLines || (line?.text.utf8.count ?? 0) > Self.longestUnwrappedLine {
                self.code(line, tokens: tokens)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                SidewaysCode(scroll: self.scroll, code: self.code(line, tokens: tokens))
            }
        }
        .padding(.vertical, 1)
        .padding(.trailing, 8)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(
            line == nil ? AnyShapeStyle(.quaternary.opacity(0.3)) :
                AnyShapeStyle(self.color(of: line).opacity(0.13)),
        )
    }

    @ContentBuilder
    private func code(_ line: FileDiff.Line?, tokens: [SyntaxToken]?) -> some View {
        let text: Text = .init(self.text(of: line, tokens: tokens))

        if self.isSelectable {
            text.textSelection(.enabled)
        } else {
            text
        }
    }

    private func text(of line: FileDiff.Line?, tokens: [SyntaxToken]?) -> AttributedString {
        guard let line, !line.text.isEmpty else {
            // An empty text has no height, which would hide blank lines.
            return AttributedString(" ")
        }

        return tokens?.reduce(into: AttributedString()) { text, token in
            var part: AttributedString = .init(token.text)
            part.foregroundColor = Self.color(of: token.kind)
            text += part
        } ?? AttributedString(line.text)
    }

    /// The colors of Xcode's default themes.
    private static func color(of kind: SyntaxToken.Kind) -> Color? {
        switch kind {
            case .attribute:
                Color(light: 0x643820, dark: 0xFD8F3F)

            case .comment:
                Color(light: 0x5D6C79, dark: 0x7F8C98)

            case .key:
                Color(light: 0x0F68A0, dark: 0x41A1C0)

            case .keyword:
                Color(light: 0x9B2393, dark: 0xFF7AB2)

            case .number:
                Color(light: 0x1C00CF, dark: 0xD9C97C)

            case .plain:
                nil

            case .string:
                Color(light: 0xC41A16, dark: 0xFF8170)

            case .type:
                Color(light: 0x3900A0, dark: 0xDABAFF)
        }
    }

    private func sign(of line: FileDiff.Line) -> String {
        switch line.kind {
            case .added:
                "+"

            case .context:
                " "

            case .removed:
                "−"
        }
    }

    private func color(of line: FileDiff.Line?) -> Color {
        switch line?.kind {
            case .added:
                .green

            case .context, nil:
                .clear

            case .removed:
                .red
        }
    }
}
