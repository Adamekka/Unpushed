//
//  DiffParser.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation

/// Parses the output of `git show --patch` with the `a/` and `b/` prefixes.
nonisolated struct DiffParser {
    struct Malformed: Error {
        let line: String
    }

    private var lines: ArraySlice<Data.SubSequence>
    private var files: [FileDiff] = []

    static func parse(_ data: Data) throws -> [FileDiff] {
        var parser: Self = .init(data)
        while !parser.lines.isEmpty {
            try parser.parseFile()
        }
        return parser.files
    }

    private init(_ data: Data) {
        // Split bytes instead of a `String`, where "\r\n" is one character and would hide the line break.
        var lines: [Data.SubSequence] = data.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
        if lines.last?.isEmpty == true {
            lines.removeLast()
        }
        self.lines = lines[...]
    }

    // MARK: - File

    private mutating func parseFile() throws {
        let header: String = self.next()
        guard header.hasPrefix("diff --git ") else {
            throw Malformed(line: header)
        }

        var path: String = Self.path(inHeader: String(header.dropFirst("diff --git ".count)))
        var change: FileDiff.Change = .modified
        var executableChange: FileDiff.ExecutableChange = .none
        var content: FileDiff.Content = .noLines
        var addedCount: Int = 0
        var removedCount: Int = 0

        while let line: String = self.peek(), !line.hasPrefix("diff --git ") {
            if line.hasPrefix("@@ ") {
                let hunks: [FileDiff.Hunk] = try self.parseHunks()
                content = .text(hunks)
                for line in hunks.flatMap(\.lines) {
                    switch line.kind {
                        case .added:
                            addedCount += 1

                        case .context:
                            break

                        case .removed:
                            removedCount += 1
                    }
                }
                continue
            }

            self.lines.removeFirst()
            if line.hasPrefix("new file mode ") {
                change = .added
            } else if line.hasPrefix("deleted file mode ") {
                change = .deleted
            } else if line == "new mode 100755" {
                executableChange = .added
            } else if line == "new mode 100644" {
                executableChange = .removed
            } else if let source: String = Self.value(of: line, after: "rename from ") {
                change = .renamed(from: source)
            } else if let source: String = Self.value(of: line, after: "copy from ") {
                change = .copied(from: source)
            } else if
                let destination: String = Self.value(of: line, after: "rename to ")
                ?? Self.value(of: line, after: "copy to ")
            {
                path = destination
            } else if line.hasPrefix("Binary files ") {
                content = .binary
            }
        }

        self.files.append(FileDiff(
            id: self.files.count,
            path: path,
            change: change,
            executableChange: executableChange,
            content: content,
            addedCount: addedCount,
            removedCount: removedCount,
        ))
    }

    /// Reads the path from `a/<path> b/<path>`.
    ///
    /// Both halves are the same length because renames and copies, the only changes with two paths, name them on their
    /// own lines. Splitting at the middle also handles paths containing " b/".
    private static func path(inHeader header: String) -> String {
        let half: Substring = header.prefix((header.count - 1) / 2)
        let unquoted: String = self.unquote(String(half))
        return unquoted.hasPrefix("a/") ? String(unquoted.dropFirst(2)) : unquoted
    }

    private static func value(of line: String, after prefix: String) -> String? {
        line.hasPrefix(prefix) ? self.unquote(String(line.dropFirst(prefix.count))) : nil
    }

    /// Undoes the C-style quoting Git uses for paths with quotes, backslashes or control characters.
    private static func unquote(_ path: String) -> String {
        guard path.count >= 2, path.hasPrefix("\""), path.hasSuffix("\"") else {
            return path
        }

        var bytes: [UInt8] = []
        var rest: Substring.UTF8View = path.dropFirst().dropLast().utf8
        while let byte: UInt8 = rest.popFirst() {
            guard byte == UInt8(ascii: "\\"), let escaped: UInt8 = rest.popFirst() else {
                bytes.append(byte)
                continue
            }

            switch escaped {
                case UInt8(ascii: "0") ... UInt8(ascii: "7"):
                    let digits: String = .init(gitOutput: [escaped] + rest.prefix(2))
                    rest = rest.dropFirst(2)
                    bytes.append(UInt8(digits, radix: 8) ?? UInt8(ascii: "?"))

                case UInt8(ascii: "a"):
                    bytes.append(7)

                case UInt8(ascii: "b"):
                    bytes.append(8)

                case UInt8(ascii: "f"):
                    bytes.append(12)

                case UInt8(ascii: "n"):
                    bytes.append(10)

                case UInt8(ascii: "r"):
                    bytes.append(13)

                case UInt8(ascii: "t"):
                    bytes.append(9)

                case UInt8(ascii: "v"):
                    bytes.append(11)

                default:
                    bytes.append(escaped)
            }
        }
        return String(gitOutput: bytes)
    }

    // MARK: - Hunks

    private mutating func parseHunks() throws -> [FileDiff.Hunk] {
        var hunks: [FileDiff.Hunk] = []
        var lineID: Int = 0
        while self.peek()?.hasPrefix("@@ ") == true {
            let header: String = self.next()
            guard
                let match = header.firstMatch(of: /^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@ ?(.*)$/),
                var oldNumber: Int = .init(match.output.1),
                var newNumber: Int = .init(match.output.3) else
            {
                throw Malformed(line: header)
            }

            // Git leaves out a count of one.
            var oldRemaining: Int = match.output.2.flatMap { Int($0) } ?? 1
            var newRemaining: Int = match.output.4.flatMap { Int($0) } ?? 1
            var lines: [FileDiff.Line] = []
            // Count lines instead of looking for the next header, because a changed line can look like one.
            while oldRemaining > 0 || newRemaining > 0 {
                guard let line: String = self.peek() else {
                    throw Malformed(line: header)
                }

                self.lines.removeFirst()
                let kind: FileDiff.Line.Kind
                switch line.utf8.first {
                    case UInt8(ascii: "+"):
                        kind = .added(newNumber: newNumber)
                        newNumber += 1
                        newRemaining -= 1

                    case UInt8(ascii: "-"):
                        kind = .removed(oldNumber: oldNumber)
                        oldNumber += 1
                        oldRemaining -= 1

                    case UInt8(ascii: " "):
                        kind = .context(oldNumber: oldNumber, newNumber: newNumber)
                        oldNumber += 1
                        newNumber += 1
                        oldRemaining -= 1
                        newRemaining -= 1

                    case UInt8(ascii: "\\"):
                        // "\ No newline at end of file" is a note about the line before it.
                        continue

                    default:
                        throw Malformed(line: line)
                }
                lines.append(FileDiff.Line(id: lineID, kind: kind, text: String(line.dropFirst())))
                lineID += 1
            }
            if self.peek()?.hasPrefix("\\") == true {
                self.lines.removeFirst()
            }
            hunks.append(FileDiff.Hunk(id: hunks.count, context: String(match.output.5), lines: lines))
        }
        return hunks
    }

    // MARK: - Lines

    private func peek() -> String? {
        self.lines.first.map(Self.text)
    }

    private mutating func next() -> String {
        Self.text(of: self.lines.removeFirst())
    }

    /// Leaves out the first half of a Windows line ending, which would be drawn as another, empty line.
    private static func text(of line: Data.SubSequence) -> String {
        String(gitOutput: line.last == UInt8(ascii: "\r") ? line.dropLast() : line)
    }
}
