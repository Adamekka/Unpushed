//
//  SyntaxColors.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

/// The parts with one color of the lines a diff shows, by line number.
nonisolated struct SyntaxColors {
    private(set) var old: [Int: [SyntaxToken]] = [:]
    private(set) var new: [Int: [SyntaxToken]] = [:]

    /// `complete` is the same change with all lines of the file. Returns `nil` for a language the app does not know.
    init?(of file: FileDiff, complete: FileDiff) {
        guard
            case let .text(hunks) = file.content,
            case let .text(completeHunks) = complete.content,
            let lexer: SyntaxLexer = .init(path: file.path) else
        {
            return nil
        }

        let shownLines: [FileDiff.Line] = hunks.flatMap(\.lines)
        let shownOld: Set<Int> = .init(shownLines.compactMap(\.oldNumber))
        let shownNew: Set<Int> = .init(shownLines.compactMap(\.newNumber))
        for hunk in completeHunks {
            var oldLexer: SyntaxLexer = lexer
            var newLexer: SyntaxLexer = lexer
            for line in hunk.lines {
                if let number: Int = line.oldNumber {
                    let tokens: [SyntaxToken] = oldLexer.tokens(in: line.text)
                    if shownOld.contains(number) {
                        self.old[number] = tokens
                    }
                }
                if let number: Int = line.newNumber {
                    let tokens: [SyntaxToken] = newLexer.tokens(in: line.text)
                    if shownNew.contains(number) {
                        self.new[number] = tokens
                    }
                }
            }
        }
    }
}
