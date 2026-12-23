//
//  SyntaxLexer.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

/// Splits the lines of a file into parts with one color. It needs all lines from the first one, because a string or a
/// comment can start many lines earlier.
nonisolated struct SyntaxLexer {
    private enum Context {
        case comment(end: SyntaxLanguage.Mark)
        /// Code inside a string.
        case interpolation(openBrackets: Int)
        case string(SyntaxLanguage.Quote)
        /// Between `<` and `>`.
        case tag
    }

    private let language: SyntaxLanguage
    /// What the next character is in, the innermost last. Empty in plain code.
    private var contexts: [Context] = []

    // The current line, as bytes, because comparing characters is many times slower.
    private var bytes: [UInt8] = []
    private var index: Int = 0
    private var parts: [(kind: SyntaxToken.Kind, end: Int)] = []

    /// Returns `nil` for a file in a language the app does not know.
    init?(path: String) {
        guard let language: SyntaxLanguage = .language(ofFile: path) else {
            return nil
        }

        self.language = language
    }

    mutating func tokens(in line: String) -> [SyntaxToken] {
        self.bytes = Array(line.utf8)
        self.index = 0
        self.parts = []

        if self.language.hasHeadings, self.contexts.isEmpty, self.bytes.first == UInt8(ascii: "#") {
            self.take(.keyword, to: self.bytes.count)
        }
        while self.index < self.bytes.count {
            switch self.contexts.last {
                case let .comment(end):
                    self.readComment(until: end)

                case .interpolation, nil:
                    self.readCode()

                case let .string(quote):
                    self.readString(quote)

                case .tag:
                    self.readTag()
            }
        }
        // Without this, a missing quote would turn the rest of the file into a string.
        let unfinished: Int? = self.contexts.firstIndex { context in
            if case let .string(quote) = context {
                !quote.isMultiline
            } else {
                false
            }
        }
        if let unfinished {
            self.contexts.removeSubrange(unfinished...)
        }

        var start: Int = 0
        return self.parts.map { kind, end in
            defer { start = end }
            return SyntaxToken(text: String(gitOutput: self.bytes[start ..< end]), kind: kind)
        }
    }

    // MARK: - Contexts

    private mutating func readComment(until end: SyntaxLanguage.Mark) {
        while self.index < self.bytes.count {
            if self.has(end) {
                self.take(.comment, to: self.index + end.bytes.count)
                self.contexts.removeLast()
                return
            }

            self.take(.comment, to: self.index + 1)
        }
    }

    private mutating func readString(_ quote: SyntaxLanguage.Quote) {
        while self.index < self.bytes.count {
            if let interpolation: SyntaxLanguage.Mark = quote.interpolation, self.has(interpolation) {
                self.take(quote.kind, to: self.index + interpolation.bytes.count)
                self.contexts.append(.interpolation(openBrackets: 1))
                return
            }

            if self.has(quote.end) {
                self.take(quote.kind, to: self.index + quote.end.bytes.count)
                self.contexts.removeLast()
                if self.isKeyBeforeIndex {
                    self.parts[self.parts.count - 1].kind = .key
                }
                return
            }

            let isEscape: Bool = quote.hasEscapes && self.bytes[self.index] == UInt8(ascii: "\\")
            self.take(quote.kind, to: self.index + (isEscape ? 2 : 1))
        }
    }

    private mutating func readTag() {
        let byte: UInt8 = self.bytes[self.index]
        if byte == UInt8(ascii: ">") {
            self.take(.keyword, to: self.index + 1)
            self.contexts.removeLast()
        } else if byte == UInt8(ascii: "/") || byte == UInt8(ascii: "?") {
            self.take(.keyword, to: self.index + 1)
        } else if Self.isWord(byte) {
            self.take(.attribute, to: self.end(from: self.index, while: Self.isTagName))
        } else if !self.startQuote() {
            self.take(.plain, to: self.index + 1)
        }
    }

    private mutating func readCode() {
        let byte: UInt8 = self.bytes[self.index]
        if Self.isSpace(byte) {
            self.take(.plain, to: self.index + 1)
        } else if self.startComment() {
            // The next step reads the rest of the comment.
        } else if self.language.isMarkup {
            self.readMarkupText()
        } else if let end: Int = self.plainKeyEnd {
            self.take(.key, to: end)
        } else if self.startQuote() {
            // The next step reads the rest of the string.
        } else if
            self.language.attributeMarks.bytes.contains(byte),
            self.byte(at: self.index + 1).map(Self.isWord) == true
        {
            self.take(.attribute, to: self.end(from: self.index + 1, while: Self.isWord))
        } else if self.language.hasNumbers, Self.isDigit(byte) {
            self.take(.number, to: self.numberEnd)
        } else if Self.isWord(byte) {
            let end: Int = self.end(from: self.index, while: Self.isWord)
            self.take(self.kind(ofWordEndingAt: end), to: end)
        } else {
            self.countBracket(byte)
            self.take(.plain, to: self.index + 1)
        }
    }

    private mutating func readMarkupText() {
        let next: UInt8? = self.byte(at: self.index + 1)
        guard
            self.bytes[self.index] == UInt8(ascii: "<"),
            let next, Self.isWord(next) || Array("/!?".utf8).contains(next) else
        {
            self.take(.plain, to: self.index + 1)
            return
        }

        self.contexts.append(.tag)
        self.take(.keyword, to: self.end(from: self.index + 2, while: Self.isTagName))
    }

    // MARK: - Starts

    private mutating func startComment() -> Bool {
        let isAfterSpace: Bool = self.byte(at: self.index - 1).map(Self.isSpace) ?? true
        for start in self.language.lineComments where self.has(start) {
            // In a shell, `#` also counts the arguments. After `:`, `//` belongs to an address.
            if isAfterSpace || (start.bytes.count > 1 && self.byte(at: self.index - 1) != UInt8(ascii: ":")) {
                self.take(.comment, to: self.bytes.count)
                return true
            }
        }
        for (start, end) in self.language.blockComments where self.has(start) {
            self.contexts.append(.comment(end: end))
            self.take(.comment, to: self.index + start.bytes.count)
            return true
        }
        return false
    }

    private mutating func startQuote() -> Bool {
        let isApostrophe: Bool = self.language.hasApostrophes && self.bytes[self.index] == UInt8(ascii: "'")
            && self.byte(at: self.index - 1).map(Self.isWord) == true
        guard
            !isApostrophe,
            let quote: SyntaxLanguage.Quote = self.language.quotes.first(where: { self.has($0.start) }) else
        {
            return false
        }

        self.contexts.append(.string(quote))
        self.take(quote.kind, to: self.index + quote.start.bytes.count)
        return true
    }

    private mutating func countBracket(_ byte: UInt8) {
        guard case let .interpolation(openBrackets) = self.contexts.last else {
            return
        }

        if Array("([{".utf8).contains(byte) {
            self.contexts[self.contexts.count - 1] = .interpolation(openBrackets: openBrackets + 1)
        } else if Array(")]}".utf8).contains(byte) {
            self.contexts.removeLast()
            if openBrackets > 1 {
                self.contexts.append(.interpolation(openBrackets: openBrackets - 1))
            }
        }
    }

    // MARK: - Words

    private func kind(ofWordEndingAt end: Int) -> SyntaxToken.Kind {
        let word: String = .init(gitOutput: self.bytes[self.index ..< end])
        let before: UInt8? = self.bytes[..<self.index].last { !Self.isSpace($0) }
        // Swift allows keywords as argument labels and as names of members. The values can end a `case`.
        let isLabel: Bool = self.language.hasKeywordLabels && self.byte(at: end) == UInt8(ascii: ":")
            && !["default", "false", "nil", "true"].contains(word)
            && (before == nil || before == UInt8(ascii: "(") || before == UInt8(ascii: ","))
        let isMember: Bool = self.byte(at: self.index - 1) == UInt8(ascii: ".")
        return if self.language.keywords.contains(word), !isLabel, !isMember {
            .keyword
        } else if self.language.hasTypes, (UInt8(ascii: "A") ... UInt8(ascii: "Z")).contains(self.bytes[self.index]) {
            .type
        } else {
            .plain
        }
    }

    private var numberEnd: Int {
        var end: Int = self.index
        while
            let byte: UInt8 = self.byte(at: end),
            // A range such as `1...3` has two numbers.
            Self.isWord(byte) || (byte == UInt8(ascii: ".") && self.byte(at: end + 1).map(Self.isDigit) == true)
        {
            end += 1
        }
        return end
    }

    /// The end of a key without quotes that starts at `index`.
    private var plainKeyEnd: Int? {
        guard
            case let .quotedOrPlain(separator) = self.language.keys,
            // YAML marks the items of a list with a dash.
            self.bytes[..<self.index].allSatisfy({ Self.isSpace($0) || $0 == UInt8(ascii: "-") }) else
        {
            return nil
        }

        let end: Int = self.end(from: self.index) { Self.isWord($0) || Array("-./@".utf8).contains($0) }
        let separatorIndex: Int = self.end(from: end, while: Self.isSpace)
        guard end > self.index, self.byte(at: separatorIndex) == separator else {
            return nil
        }

        // An address such as `https://` and a selector such as `a:hover` have no space there.
        let isKey: Bool = separator != UInt8(ascii: ":")
            || self.byte(at: separatorIndex + 1).map(Self.isSpace) ?? true
        return isKey ? end : nil
    }

    /// Whether the string that ends before `index` is the name of a setting.
    private var isKeyBeforeIndex: Bool {
        guard self.contexts.isEmpty else {
            return false
        }

        return switch self.language.keys {
            case .none:
                false

            case let .quoted(separator), let .quotedOrPlain(separator):
                self.byte(at: self.end(from: self.index, while: Self.isSpace)) == separator
        }
    }

    // MARK: - Bytes

    private func byte(at index: Int) -> UInt8? {
        self.bytes.indices.contains(index) ? self.bytes[index] : nil
    }

    private func has(_ mark: SyntaxLanguage.Mark) -> Bool {
        self.bytes[self.index...].starts(with: mark.bytes)
    }

    private func end(from start: Int, while isIncluded: (UInt8) -> Bool) -> Int {
        self.bytes[min(start, self.bytes.count)...].firstIndex { !isIncluded($0) } ?? self.bytes.count
    }

    private mutating func take(_ kind: SyntaxToken.Kind, to end: Int) {
        self.index = min(end, self.bytes.count)
        if self.parts.last?.kind == kind {
            self.parts[self.parts.count - 1].end = self.index
        } else {
            self.parts.append((kind, self.index))
        }
    }

    private static func isSpace(_ byte: UInt8) -> Bool {
        byte == UInt8(ascii: " ") || byte == UInt8(ascii: "\t") || byte == UInt8(ascii: "\r")
    }

    private static func isDigit(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "0") ... UInt8(ascii: "9")).contains(byte)
    }

    /// Includes every character outside ASCII, so a letter with an accent never ends a word.
    private static func isWord(_ byte: UInt8) -> Bool {
        self.isDigit(byte)
            || (UInt8(ascii: "a") ... UInt8(ascii: "z")).contains(byte)
            || (UInt8(ascii: "A") ... UInt8(ascii: "Z")).contains(byte)
            || byte == UInt8(ascii: "_") || byte == UInt8(ascii: "$") || byte >= 0x80
    }

    private static func isTagName(_ byte: UInt8) -> Bool {
        self.isWord(byte) || byte == UInt8(ascii: "-") || byte == UInt8(ascii: ":") || byte == UInt8(ascii: ".")
    }
}
