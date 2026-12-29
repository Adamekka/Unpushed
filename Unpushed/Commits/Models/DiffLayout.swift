//
//  DiffLayout.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation

/// Where each row of a diff is. The app measures all rows at once, so nothing has to be measured while the user
/// scrolls.
struct DiffLayout {
    enum Version: CaseIterable {
        case new
        case old

        func line(in row: FileDiff.Row) -> FileDiff.Line? {
            switch self {
                case .new:
                    row.new

                case .old:
                    row.old
            }
        }

        func number(of line: FileDiff.Line) -> Int? {
            switch self {
                case .new:
                    line.newNumber

                case .old:
                    line.oldNumber
            }
        }
    }

    struct Row {
        enum Content {
            /// The code around the lines that follow, usually the enclosing function.
            case hunk(String)
            case lines(FileDiff.Row)
            case note(String)
            /// The name of the file.
            case title
        }

        /// Position in `files`.
        let file: Int
        let content: Content
    }

    /// A part of the page with the file before or after the commit.
    struct Side {
        let version: Version
        let x: CGFloat
        let width: CGFloat

        var codeX: CGFloat {
            self.x + DiffLayout.numberWidth + DiffLayout.signWidth
        }

        /// A window can be narrower than what is around the code.
        var codeWidth: CGFloat {
            max(1, self.x + self.width - self.codeX - DiffLayout.trailingPadding)
        }
    }

    /// One side of a row.
    private struct Place: Hashable {
        let row: Int
        let version: Version
    }

    static let numberWidth: CGFloat = 40
    static let signWidth: CGFloat = 18
    static let trailingPadding: CGFloat = 8
    static let linePadding: CGFloat = 1
    static let dividerWidth: CGFloat = 1
    static let titleHeight: CGFloat = 31
    private static let hunkHeight: CGFloat = 21
    private static let noteHeight: CGFloat = 48
    /// A longer line wraps anyway, or the page would be too wide to scroll through.
    private static let longestUnwrappedLine: Int = 1000

    let files: [FileDiff]
    let rows: [Row]
    /// The position in `rows` of each file's title.
    let titles: [Int]
    /// Where each row starts, and the end of the last one.
    private(set) var tops: [CGFloat] = []
    private(set) var pageWidth: CGFloat
    /// How much of the longest line does not fit next to the other side.
    private(set) var overflow: CGFloat = 0
    /// Where the lines on screen end, for each text that needs several.
    private var lineEnds: [Place: [Int]] = [:]
    private var wrapsLines: Bool

    var height: CGFloat {
        self.tops[self.rows.count]
    }

    init(files: [FileDiff], collapsed: Set<FileDiff.ID>, pageWidth: CGFloat, wrapsLines: Bool) {
        var rows: [Row] = []
        var titles: [Int] = []
        for (index, file) in files.enumerated() {
            titles.append(rows.count)
            rows.append(Row(file: index, content: .title))
            if collapsed.contains(file.id) {
                continue
            }

            switch file.content {
                case .binary:
                    rows.append(Row(file: index, content: .note(String(localized: "Binary file"))))

                case .noLines:
                    rows.append(Row(file: index, content: .note(String(localized: "No changed lines"))))

                case let .text(hunks):
                    for hunk in hunks {
                        rows.append(Row(file: index, content: .hunk(hunk.context.isEmpty ? "⋯" : "⋯  \(hunk.context)")))
                        rows.append(contentsOf: hunk.rows.map { Row(file: index, content: .lines($0)) })
                    }
            }
        }
        self.files = files
        self.rows = rows
        self.titles = titles
        self.pageWidth = pageWidth
        self.wrapsLines = wrapsLines
        self.place(pageWidth: pageWidth, wrapsLines: wrapsLines)
    }

    mutating func place(pageWidth: CGFloat, wrapsLines: Bool) {
        self.pageWidth = pageWidth
        self.wrapsLines = wrapsLines
        self.overflow = 0
        self.lineEnds = [:]
        self.tops = [0]
        self.tops.reserveCapacity(self.rows.count + 1)
        var top: CGFloat = 0
        var sides: [Side] = []
        for (index, row) in self.rows.enumerated() {
            switch row.content {
                case .hunk:
                    top += Self.hunkHeight

                case let .lines(lines):
                    // Both sides are as high as the one with more text.
                    var lineCount: Int = 1
                    for side in sides {
                        guard let line: FileDiff.Line = side.version.line(in: lines) else {
                            continue
                        }

                        if self.wraps(line.text) {
                            let ends: [Int] = CodeText.lineEnds(in: line.text, width: side.codeWidth)
                            if ends.count > 1 {
                                self.lineEnds[Place(row: index, version: side.version)] = ends
                                lineCount = max(lineCount, ends.count)
                            }
                        } else {
                            self.overflow = max(
                                self.overflow,
                                (CodeText.width(of: line.text) - side.codeWidth).rounded(.up),
                            )
                        }
                    }
                    top += CGFloat(lineCount) * CodeText.lineHeight + 2 * Self.linePadding

                case .note:
                    top += Self.noteHeight

                case .title:
                    sides = self.sides(of: self.files[row.file])
                    top += Self.titleHeight
            }
            self.tops.append(top)
        }
    }

    func wraps(_ text: String) -> Bool {
        self.wrapsLines || text.utf8.count > Self.longestUnwrappedLine
    }

    /// Where each line of a row's `text` on screen ends, in UTF-16.
    func lineEnds(ofRow row: Int, version: Version, text: String) -> [Int] {
        self.lineEnds[Place(row: row, version: version)] ?? [text.utf16.count]
    }

    /// A new or deleted file has nothing to compare, so its lines get the whole width.
    func sides(of file: FileDiff) -> [Side] {
        switch file.change {
            case .added:
                return [Side(version: .new, x: 0, width: self.pageWidth)]

            case .copied, .modified, .renamed:
                // Half a point would blur the divider on a display that is not Retina.
                let oldWidth: CGFloat = ((self.pageWidth - Self.dividerWidth) / 2).rounded(.down)
                let newX: CGFloat = oldWidth + Self.dividerWidth
                return [
                    Side(version: .old, x: 0, width: oldWidth),
                    Side(version: .new, x: newX, width: self.pageWidth - newX),
                ]

            case .deleted:
                return [Side(version: .old, x: 0, width: self.pageWidth)]
        }
    }

    /// The row at a height, or the closest one. `nil` without any rows.
    func row(at y: CGFloat) -> Int? {
        guard !self.rows.isEmpty else {
            return nil
        }

        var lower: Int = 0
        var upper: Int = self.rows.count - 1
        while lower < upper {
            let middle: Int = (lower + upper + 1) / 2
            if self.tops[middle] <= y {
                lower = middle
            } else {
                upper = middle - 1
            }
        }
        return lower
    }
}
