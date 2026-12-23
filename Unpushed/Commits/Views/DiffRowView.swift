//
//  DiffRowView.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

/// A line before the commit on the left and after it on the right.
struct DiffRowView: View {
    let row: FileDiff.Row
    /// A new or deleted file has nothing to compare, so its lines get the whole width.
    let change: FileDiff.Change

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
    }

    private var old: some View {
        self.side(self.row.old, number: self.row.old?.oldNumber)
    }

    private var new: some View {
        self.side(self.row.new, number: self.row.new?.newNumber)
    }

    private func side(_ line: FileDiff.Line?, number: Int?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text(verbatim: number.map(String.init) ?? "")
                .foregroundStyle(.tertiary)
                .frame(width: 40, alignment: .trailing)
            Text(verbatim: line.map(self.sign) ?? "")
                .frame(width: 18)
                .foregroundStyle(self.color(of: line))
            // An empty text has no height, which would hide blank lines.
            Text(verbatim: line.map(\.text).flatMap { $0.isEmpty ? nil : $0 } ?? " ")
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(.vertical, 1)
        .padding(.trailing, 8)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(
            line == nil ? AnyShapeStyle(.quaternary.opacity(0.3)) :
                AnyShapeStyle(self.color(of: line).opacity(0.13)),
        )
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
