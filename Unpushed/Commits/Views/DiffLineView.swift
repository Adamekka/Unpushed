//
//  DiffLineView.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct DiffLineView: View {
    let line: FileDiff.Line

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            self.number(self.numbers.old)
            self.number(self.numbers.new)
            Text(verbatim: self.sign)
                .frame(width: 18)
                .foregroundStyle(self.color)
            // An empty text has no height, which would hide blank lines.
            Text(verbatim: self.line.text.isEmpty ? " " : self.line.text)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: 12, design: .monospaced))
        .padding(.vertical, 1)
        .padding(.trailing)
        .background(self.color.opacity(0.13))
    }

    private var numbers: (old: Int?, new: Int?) {
        switch self.line.kind {
            case let .added(newNumber):
                (nil, newNumber)

            case let .context(oldNumber, newNumber):
                (oldNumber, newNumber)

            case let .removed(oldNumber):
                (oldNumber, nil)
        }
    }

    private var sign: String {
        switch self.line.kind {
            case .added:
                "+"

            case .context:
                " "

            case .removed:
                "−"
        }
    }

    private var color: Color {
        switch self.line.kind {
            case .added:
                .green

            case .context:
                .clear

            case .removed:
                .red
        }
    }

    private func number(_ number: Int?) -> some View {
        Text(verbatim: number.map(String.init) ?? "")
            .foregroundStyle(.tertiary)
            .frame(width: 44, alignment: .trailing)
    }
}
