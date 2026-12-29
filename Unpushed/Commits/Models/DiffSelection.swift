//
//  DiffSelection.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

/// The selected text on one side of a diff.
struct DiffSelection: Equatable {
    struct Position: Comparable {
        /// Position in the rows of the layout.
        let row: Int
        /// Position in the text of the row, in UTF-16.
        let offset: Int

        static func < (left: Self, right: Self) -> Bool {
            (left.row, left.offset) < (right.row, right.offset)
        }
    }

    let version: DiffLayout.Version
    /// What the click that started the selection selected: a place, a word or a line.
    let origin: Range<Position>
    private(set) var range: Range<Position>

    init(version: DiffLayout.Version, origin: Range<Position>) {
        self.version = version
        self.origin = origin
        self.range = origin
    }

    mutating func extend(to position: Position) {
        self.range = min(position, self.origin.lowerBound) ..< max(position, self.origin.upperBound)
    }

    /// The selected part of a row whose text has `count` characters.
    func offsets(inRow row: Int, count: Int) -> Range<Int> {
        guard self.range.lowerBound.row <= row, row <= self.range.upperBound.row else {
            return 0 ..< 0
        }

        let lower: Int = row == self.range.lowerBound.row ? min(self.range.lowerBound.offset, count) : 0
        let upper: Int = row == self.range.upperBound.row ? min(self.range.upperBound.offset, count) : count
        return lower ..< upper
    }

    func text(in layout: DiffLayout) -> String {
        (self.range.lowerBound.row ... self.range.upperBound.row)
            .compactMap { row in
                guard
                    case let .lines(lines) = layout.rows[row].content,
                    let text: String = self.version.line(in: lines)?.text else
                {
                    return nil
                }

                let offsets: Range<Int> = self.offsets(inRow: row, count: text.utf16.count)
                return text.utf16Slice(offsets)
            }
            .joined(separator: "\n")
    }
}
