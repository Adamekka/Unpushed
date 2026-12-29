//
//  DiffLayoutTests.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import AppKit
import Testing

struct DiffLayoutTests {
    // MARK: - Lines

    @Test(arguments: [
        "let short = 1",
        "let projects = self.store.withOtherBranches.compactMap { project in return project.branches }",
        "                                        deeply(indented: true)",
        "https://example.com/an/address/that/is/longer/than/one/line/and/has/no/spaces/in/it",
        "words with a run of spaces at the end of a line            and more words after them",
        "\tself.tabs.are(wider: than).one(column: true) // and this line does not fit",
        "Příliš žluťoučký kůň úpěl ďábelské ódy a tento řádek se nevejde na šířku",
        "日本語のテキストは一文字で二列を使うのでこの行は一行に入りません",
        "👩‍💻👩‍💻👩‍💻👩‍💻👩‍💻👩‍💻👩‍💻👩‍💻👩‍💻👩‍💻👩‍💻👩‍💻👩‍💻👩‍💻👩‍💻👩‍💻",
    ])
    func `every line fits and none is lost`(text: String) {
        let width: CGFloat = 40 * CodeText.columnWidth
        let ends: [Int] = CodeText.lineEnds(in: text, width: width)

        #expect(ends.last == text.utf16.count)
        #expect(ends == ends.uniqued.sorted())
        for (start, end) in zip([0] + ends, ends) {
            let line: String = text.utf16Slice(start ..< end)
            // The spaces between two lines may stick out.
            let shown: String = .init(line.reversed().drop { $0 == " " }.reversed())
            #expect(CodeText.width(of: shown) <= width + 0.01, "\(line)")
        }
    }

    @Test
    func `breaks code at spaces like Core Text`() {
        // Core Text also keeps some signs with the word before them, such as a period, which is not worth its time
        // here.
        let width: CGFloat = 40 * CodeText.columnWidth
        for text in [
            "let projects = self.store.withOtherBranches.compactMap { project in return project.branches }",
            "words with a run of spaces at the end of a line            and more words after them",
            "                                                          a line far to the right",
            // Core Text measures these in parts.
            String(repeating: "one line of a file without line breaks ", count: 300),
            "before" + String(repeating: " ", count: 5000) + "after a very long run of spaces, for the last time",
        ] {
            // The accent is ignored by the width, but such a text is measured by Core Text.
            let accented: String = text.replacing("r", with: "ř")
            #expect(CodeText.lineEnds(in: text, width: width) == CodeText.lineEnds(in: accented, width: width))
        }
    }

    @Test
    func `an empty line and a narrow window still have lines`() {
        #expect(CodeText.lineEnds(in: "", width: 100) == [0])
        #expect(CodeText.lineEnds(in: "abc", width: 1) == [1, 2, 3])
        #expect(CodeText.lineEnds(in: "日本", width: 1) == [1, 2])
        // Half of an emoji must not stop the app.
        #expect(CodeText.lineEnds(in: "👍👍", width: 1).last == 4)
        #expect("👍".utf16Slice(0 ..< 1) == "\u{FFFD}")
    }

    @Test
    func `a tab reaches to the next fourth column`() {
        #expect(abs(CodeText.width(of: "\tx") - 5 * CodeText.columnWidth) < 0.01)
        #expect(abs(CodeText.width(of: "abc\tx") - 5 * CodeText.columnWidth) < 0.01)
        // After the twelve tab stops AppKit has.
        #expect(abs(CodeText.width(of: String(repeating: "\t", count: 20)) - 80 * CodeText.columnWidth) < 0.01)
    }

    // MARK: - Rows

    @Test
    func `both sides are as high as the longer one`() throws {
        let long: String = .init(repeating: "word ", count: 40)
        let files: [FileDiff] = try Self.files(removed: ["short"], added: [long])
        let layout: DiffLayout = .init(files: files, collapsed: [], pageWidth: 600, wrapsLines: true)

        let newSide: DiffLayout.Side = try #require(layout.sides(of: files[0]).last)
        let lineCount: Int = CodeText.lineEnds(in: long, width: newSide.codeWidth).count
        #expect(lineCount > 2)
        #expect(layout.tops[3] - layout.tops[2] == CGFloat(lineCount) * CodeText.lineHeight + 2)
        #expect(layout.overflow == 0)
    }

    @Test
    func `without wrapping the page is wide enough for the longest line`() throws {
        let long: String = .init(repeating: "word ", count: 40)
        let files: [FileDiff] = try Self.files(removed: ["short"], added: [long])
        var layout: DiffLayout = .init(files: files, collapsed: [], pageWidth: 600, wrapsLines: false)

        let newSide: DiffLayout.Side = try #require(layout.sides(of: files[0]).last)
        #expect(layout.tops[3] - layout.tops[2] == CodeText.lineHeight + 2)
        #expect(layout.overflow >= CodeText.width(of: long) - newSide.codeWidth)

        // The space for that line goes away together with it.
        layout = DiffLayout(files: files, collapsed: [files[0].id], pageWidth: 600, wrapsLines: false)
        #expect(layout.overflow == 0)
        #expect(layout.rows.count == 1)
    }

    @Test
    func `finds the row at a height`() throws {
        let files: [FileDiff] = try Self.files(removed: ["a", "b"], added: ["c"])
        let layout: DiffLayout = .init(files: files, collapsed: [], pageWidth: 600, wrapsLines: true)

        #expect(layout.row(at: -100) == 0)
        for row in layout.rows.indices {
            #expect(layout.row(at: layout.tops[row]) == row)
            #expect(layout.row(at: layout.tops[row + 1] - 0.5) == row)
        }
        #expect(layout.row(at: layout.height + 100) == layout.rows.count - 1)
        #expect(DiffLayout(files: [], collapsed: [], pageWidth: 600, wrapsLines: true).row(at: 0) == nil)
    }

    static func files(removed: [String], added: [String]) throws -> [FileDiff] {
        let lines: [String] = [
            "diff --git a/file.txt b/file.txt", "index 1..2 100644", "--- a/file.txt", "+++ b/file.txt",
            "@@ -1,\(removed.count) +1,\(added.count) @@",
        ] + removed.map { "-\($0)" } + added.map { "+\($0)" }
        return try DiffParser.parse(Data(lines.joined(separator: "\n").utf8))
    }
}
