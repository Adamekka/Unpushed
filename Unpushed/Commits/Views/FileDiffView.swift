//
//  FileDiffView.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct FileDiffView: View {
    /// One flat list, because a lazy stack mixes up rows of nested lists that count from zero again.
    private enum Row: Identifiable {
        case hunk(FileDiff.Hunk)
        case lines(FileDiff.Row, id: FileDiff.Line.ID)

        var id: String {
            switch self {
                case let .hunk(hunk):
                    "hunk \(hunk.id)"

                case let .lines(_, id):
                    "line \(id)"
            }
        }
    }

    /// Generated files, such as lockfiles and project files, start collapsed.
    private static let largestExpandedDiff: Int = 1000

    let file: FileDiff
    let colors: SyntaxColors?
    let wrapsLines: Bool
    let scroll: SidewaysScroll
    @State private var isExpanded: Bool

    init(file: FileDiff, colors: SyntaxColors?, wrapsLines: Bool, scroll: SidewaysScroll) {
        self.file = file
        self.colors = colors
        self.wrapsLines = wrapsLines
        self.scroll = scroll
        self._isExpanded = State(initialValue: file.addedCount + file.removedCount <= Self.largestExpandedDiff)
    }

    var body: some View {
        Section {
            if self.isExpanded {
                switch self.file.content {
                    case .binary:
                        self.note("Binary file")

                    case .noLines:
                        self.note("No changed lines")

                    case let .text(hunks):
                        ForEach(self.rows(of: hunks)) { row in
                            switch row {
                                case let .hunk(hunk):
                                    Text(hunk.context.isEmpty ? "⋯" : "⋯  \(hunk.context)")
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                        .padding(.horizontal)
                                        .padding(.vertical, 4)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(.quaternary.opacity(0.4))

                                case let .lines(row, _):
                                    DiffRowView(
                                        row: row,
                                        change: self.file.change,
                                        colors: self.colors,
                                        wrapsLines: self.wrapsLines,
                                        scroll: self.scroll,
                                    )
                            }
                        }
                }
            }
        } header: {
            self.header
        }
    }

    private var header: some View {
        Button {
            self.isExpanded.toggle()
        } label: {
            HStack(spacing: 8) {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .rotationEffect(.degrees(self.isExpanded ? 90 : 0))
                    .foregroundStyle(.secondary)
                Text(self.file.path)
                    .fontWeight(.medium)
                    .lineLimit(1)
                    .truncationMode(.middle)
                ForEach([self.changeNote, self.executableNote].compactMap(\.self), id: \.self) { note in
                    Text(note)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                ChangeCounts(added: self.file.addedCount, removed: self.file.removedCount)
            }
            .font(.callout)
            .padding(.horizontal)
            .padding(.vertical, 8)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
        .overlay(alignment: .bottom) { Divider() }
    }

    private func rows(of hunks: [FileDiff.Hunk]) -> [Row] {
        hunks.flatMap { hunk in
            [.hunk(hunk)] + hunk.rows.compactMap { row in (row.old ?? row.new).map { .lines(row, id: $0.id) } }
        }
    }

    private var changeNote: String? {
        switch self.file.change {
            case .added:
                String(localized: "new")

            case let .copied(source):
                String(localized: "copied from \(source)")

            case .deleted:
                String(localized: "deleted")

            case .modified:
                nil

            case let .renamed(source):
                String(localized: "was \(source)")
        }
    }

    private var executableNote: String? {
        switch self.file.executableChange {
            case .added:
                String(localized: "now executable")

            case .none:
                nil

            case .removed:
                String(localized: "no longer executable")
        }
    }

    private func note(_ text: LocalizedStringKey) -> some View {
        Text(text)
            .foregroundStyle(.secondary)
            .padding()
    }
}
