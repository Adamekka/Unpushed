//
//  DiffParserTests.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation
import Testing

struct DiffParserTests {
    @Test
    func `numbers lines and counts changes`() throws {
        // Context lines start with a space, which the rule reads as wrongly indented code.
        // swiftlint:disable indentation_width
        let files: [FileDiff] = try self.parse("""
            diff --git a/main.swift b/main.swift
            index 1..2 100644
            --- a/main.swift
            +++ b/main.swift
            @@ -10,3 +10,4 @@ func run() {
             let a = 1
            -let b = 2
            +let b = 3
            +let c = 4
             print(a)

            """)
        // swiftlint:enable indentation_width

        let file: FileDiff = try #require(files.first)
        #expect(files.count == 1)
        #expect(file.path == "main.swift")
        #expect(file.change == .modified)
        #expect(file.addedCount == 2)
        #expect(file.removedCount == 1)
        let lines: [FileDiff.Line] = [
            FileDiff.Line(id: 0, kind: .context(oldNumber: 10, newNumber: 10), text: "let a = 1"),
            FileDiff.Line(id: 1, kind: .removed(oldNumber: 11), text: "let b = 2"),
            FileDiff.Line(id: 2, kind: .added(newNumber: 11), text: "let b = 3"),
            FileDiff.Line(id: 3, kind: .added(newNumber: 12), text: "let c = 4"),
            FileDiff.Line(id: 4, kind: .context(oldNumber: 12, newNumber: 13), text: "print(a)"),
        ]
        #expect(file.content == .text([FileDiff.Hunk(id: 0, context: "func run() {", lines: lines)]))
    }

    @Test
    func `tells when a file becomes executable`() throws {
        let files: [FileDiff] = try self.parse("""
            diff --git a/run.sh b/run.sh
            old mode 100644
            new mode 100755
            diff --git a/old.sh b/new.sh
            old mode 100755
            new mode 100644
            similarity index 100%
            rename from old.sh
            rename to new.sh
            diff --git a/notes b/notes
            index 1..2 100755
            --- a/notes
            +++ b/notes
            @@ -1 +1 @@
            -new mode 100644
            +new mode 100755

            """)

        #expect(files.map(\.executableChange) == [.added, .removed, .none])
        #expect(files.map(\.change) == [.modified, .renamed(from: "old.sh"), .modified])
        #expect(files[0].content == .noLines)
    }

    @Test
    func `treats changed lines that look like headers as content`() throws {
        let files: [FileDiff] = try self.parse("""
            diff --git a/notes b/notes
            --- a/notes
            +++ b/notes
            @@ -1,2 +1,2 @@
            --- old title
            -diff --git a/x b/x
            +++ new title
            +@@ -1 +1 @@
            diff --git a/other b/other
            new file mode 100644

            """)

        #expect(files.map(\.path) == ["notes", "other"])
        #expect(files[0].removedCount == 2)
        #expect(files[0].addedCount == 2)
        #expect(files[1].change == .added)
        #expect(files[1].content == .noLines)
    }

    @Test
    func `ignores missing newline notes`() throws {
        let files: [FileDiff] = try self.parse("""
            diff --git a/a b/a
            --- a/a
            +++ b/a
            @@ -1 +1 @@
            -old
            \\ No newline at end of file
            +new
            \\ No newline at end of file
            diff --git a/b b/b
            deleted file mode 100644

            """)

        #expect(files.map(\.path) == ["a", "b"])
        #expect(files[0].addedCount == 1)
        #expect(files[1].change == .deleted)
    }

    @Test
    func `leaves out Windows line endings`() throws {
        let files: [FileDiff] = try self.parse(
            "diff --git a/a b/a\n@@ -1,2 +1,3 @@ title\r\n one\r\n-two\r\n+two\n+\r\n",
        )

        guard case let .text(hunks)? = files.first?.content else {
            Issue.record("There is no text")
            return
        }

        #expect(hunks.map(\.context) == ["title"])
        #expect(hunks.flatMap(\.lines).map(\.text) == ["one", "two", "two", ""])
    }

    @Test
    func `rejects a diff that ends early`() {
        #expect(throws: DiffParser.Malformed.self) {
            try self.parse("diff --git a/a b/a\n@@ -1,2 +1,2 @@\n one\n")
        }
    }

    @Test
    func `puts changed lines next to each other`() throws {
        // Context lines start with a space, which the rule reads as wrongly indented code.
        // swiftlint:disable indentation_width
        let files: [FileDiff] = try self.parse("""
            diff --git a/a b/a
            @@ -1,5 +1,6 @@
            -one
            -two
            +ONE
             three
            +new
             four
            -five
            +FIVE
            +six

            """)
        // swiftlint:enable indentation_width
        guard case let .text(hunks) = files[0].content else {
            Issue.record("The file has lines.")
            return
        }

        #expect(hunks[0].rows.map { [$0.old?.text, $0.new?.text] } == [
            ["one", "ONE"], ["two", nil], ["three", "three"], [nil, "new"], ["four", "four"], ["five", "FIVE"],
            [nil, "six"],
        ])
    }

    private func parse(_ text: String) throws -> [FileDiff] {
        try DiffParser.parse(Data(text.utf8))
    }
}
