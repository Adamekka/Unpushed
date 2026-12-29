//
//  CodeText.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import AppKit

/// Measures code and breaks it into the lines it needs on screen.
enum CodeText {
    static let font: NSFont = .monospacedSystemFont(ofSize: 12, weight: .regular)
    static let lineHeight: CGFloat = 15
    static let columnWidth: CGFloat = NSAttributedString(string: "0", attributes: [.font: Self.font]).size().width
    /// A tab reaches to the next fourth column. AppKit has only twelve tab stops of its own, and everything after them
    /// would be in one place.
    static let paragraphStyle: NSParagraphStyle = {
        let style: NSMutableParagraphStyle = .init()
        style.tabStops = []
        style.defaultTabInterval = 4 * Self.columnWidth
        return style
    }()

    /// Where each line on screen ends, in UTF-16. An empty text has one line.
    static func lineEnds(in text: String, width: CGFloat) -> [Int] {
        guard self.hasOneColumnPerByte(text) else {
            return self.measuredLineEnds(in: text, width: width)
        }

        let columns: Int = max(1, Int(width / self.columnWidth))
        guard text.utf8.count > columns else {
            return [text.utf8.count]
        }

        // Asking Core Text takes about 50 times as long, and changing the width of the window breaks every line again.
        var bytes: [UInt8] = .init(text.utf8)
        let count: Int = bytes.count
        // Ends the search for the last space of the text.
        bytes.append(0)
        let space: UInt8 = .init(ascii: " ")
        var ends: [Int] = []
        var start: Int = 0
        while count - start > columns {
            var end: Int = start + columns
            // The spaces between two lines may stick out.
            if let lastSpace: Int = bytes[start ... end].lastIndex(of: space) {
                end = lastSpace + 1
                while bytes[end] == space {
                    end += 1
                }
            }
            ends.append(end)
            start = end
        }
        if start < count {
            ends.append(count)
        }
        return ends
    }

    /// The width of the text in one line.
    static func width(of text: String) -> CGFloat {
        if self.hasOneColumnPerByte(text) {
            return CGFloat(text.utf8.count) * self.columnWidth
        }
        let line: CTLine = CTLineCreateWithAttributedString(self.code(text))
        return CTLineGetTypographicBounds(line, nil, nil, nil)
    }

    /// Letters of other alphabets and emoji can be wider, and tabs depend on what is before them.
    private static func hasOneColumnPerByte(_ text: String) -> Bool {
        text.utf8.allSatisfy { (0x20 ... 0x7E).contains($0) }
    }

    private static func measuredLineEnds(in text: String, width: CGFloat) -> [Int] {
        let code: NSAttributedString = self.code(text)
        var ends: [Int] = []
        var start: Int = 0
        // Core Text needs longer for each line when more text follows it. A file without line breaks would stop the app
        // for seconds, so it is measured in parts.
        var partLength: Int = 2000
        while start < code.length {
            let part: NSRange = .init(location: start, length: min(partLength, code.length - start))
            let typesetter: CTTypesetter = CTTypesetterCreateWithAttributedString(code.attributedSubstring(from: part))
            while start < part.upperBound {
                // A character can be wider than the window. Without one in each line, this would never end.
                let length: Int = max(1, CTTypesetterSuggestLineBreak(typesetter, start - part.location, width))
                // The text after a line decides where it ends, so the lines at the end of a part are measured again.
                guard part.upperBound == code.length || start + length <= part.location + partLength / 2 else {
                    break
                }

                start += length
                ends.append(start)
            }
            if start == part.location {
                // One line is longer than the part, for example because of its spaces.
                partLength *= 2
            }
        }
        return ends
    }

    private static func code(_ text: String) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.font: self.font, .paragraphStyle: self.paragraphStyle])
    }
}
