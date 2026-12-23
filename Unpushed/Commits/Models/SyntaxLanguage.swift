//
//  SyntaxLanguage.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation

/// What `SyntaxLexer` has to know about a language. It covers the ones in the organization's repositories.
nonisolated struct SyntaxLanguage {
    /// Text to look for, as bytes, because `SyntaxLexer` reads bytes.
    struct Mark: ExpressibleByStringLiteral {
        let bytes: [UInt8]

        init(stringLiteral text: String) {
            self.bytes = Array(text.utf8)
        }
    }

    struct Quote {
        let start: Mark
        let end: Mark
        var kind: SyntaxToken.Kind = .string
        var isMultiline: Bool = false
        /// Whether a backslash takes away the meaning of the next character.
        var hasEscapes: Bool = true
        /// Starts code inside the string, which ends with the matching bracket.
        var interpolation: Mark? = nil
    }

    enum Keys {
        case none
        /// Names in quotes, such as in JSON.
        case quoted(separator: UInt8)
        /// Also names without quotes at the start of a line, such as in YAML.
        case quotedOrPlain(separator: UInt8)
    }

    var lineComments: [Mark] = []
    var blockComments: [(start: Mark, end: Mark)] = []
    /// A quote that starts with another one comes before it.
    var quotes: [Quote] = []
    /// Whether a single quote inside a word is an apostrophe.
    var hasApostrophes: Bool = false
    var keywords: Set<String> = []
    /// Whether a keyword before a colon can be the name of an argument or a property.
    var hasKeywordLabels: Bool = false
    /// Whether the names of types start with a capital letter.
    var hasTypes: Bool = false
    var hasNumbers: Bool = true
    /// Characters that turn the word after them into an attribute.
    var attributeMarks: Mark = ""
    var keys: Keys = .none
    /// Whether everything outside `<` and `>` is text.
    var isMarkup: Bool = false
    /// Whether a line starting with `#` is a heading.
    var hasHeadings: Bool = false

    // MARK: - Files

    /// Returns `nil` for a file without colors.
    static func language(ofFile path: String) -> Self? {
        let file: URL = .init(filePath: path)
        return switch file.pathExtension.lowercased() {
            case "bash", "command", "fish", "sh", "zsh":
                self.shell

            case "cjs", "js", "jsx", "mjs", "mts", "ts", "tsx":
                self.javaScript

            case "conf", "env", "ini", "toml", "xcconfig":
                self.settings

            case "css", "scss":
                self.css

            case "entitlements", "html", "plist", "stringsdict", "svg", "xcprivacy", "xcscheme", "xml":
                self.markup

            case "json", "jsonc", "resolved", "storekit", "webmanifest", "xcproj", "xcstrings":
                self.json

            case "md":
                self.markdown

            case "py":
                self.python

            case "strings":
                self.strings

            case "swift":
                self.swift

            case "yaml", "yml":
                self.yaml

            default:
                if file.lastPathComponent.hasPrefix("Dockerfile") {
                    self.dockerfile
                } else if file.lastPathComponent.hasPrefix(".") {
                    // Such as `.gitignore` and `.env.example`.
                    self.settings
                } else {
                    nil
                }
        }
    }

    // MARK: - Languages

    private static let css: Self = .init(
        blockComments: [(start: "/*", end: "*/")],
        quotes: [Quote(start: "\"", end: "\""), Quote(start: "'", end: "'")],
        attributeMarks: "@#",
        keys: .quotedOrPlain(separator: UInt8(ascii: ":")),
    )

    private static let dockerfile: Self = .init(
        lineComments: ["#"],
        quotes: [
            Quote(start: "\"", end: "\"", isMultiline: true),
            Quote(start: "'", end: "'", isMultiline: true, hasEscapes: false),
        ],
        hasApostrophes: true,
        keywords: [
            "ADD", "ARG", "AS", "CMD", "COPY", "ENTRYPOINT", "ENV", "EXPOSE", "FROM", "HEALTHCHECK", "LABEL",
            "ONBUILD", "RUN", "SHELL", "STOPSIGNAL", "USER", "VOLUME", "WORKDIR",
        ],
    )

    private static let javaScript: Self = .init(
        lineComments: ["//"],
        blockComments: [(start: "/*", end: "*/")],
        quotes: [
            Quote(start: "\"", end: "\""),
            Quote(start: "'", end: "'"),
            Quote(start: "`", end: "`", isMultiline: true, interpolation: "${"),
        ],
        keywords: [
            "abstract", "any", "as", "async", "await", "boolean", "break", "case", "catch", "class", "const",
            "continue", "debugger", "declare", "default", "delete", "do", "else", "enum", "export", "extends", "false",
            "finally", "for", "from", "function", "if", "implements", "import", "in", "infer", "instanceof",
            "interface", "is", "keyof", "let", "namespace", "never", "new", "null", "number", "of", "private",
            "protected", "public", "readonly", "return", "satisfies", "static", "string", "super", "switch", "this",
            "throw", "true", "try", "type", "typeof", "undefined", "unknown", "var", "void", "while", "yield",
        ],
        hasKeywordLabels: true,
        hasTypes: true,
        attributeMarks: "@",
    )

    private static let json: Self = .init(
        lineComments: ["//"],
        blockComments: [(start: "/*", end: "*/")],
        quotes: [Quote(start: "\"", end: "\"")],
        keywords: ["false", "null", "true"],
        keys: .quoted(separator: UInt8(ascii: ":")),
    )

    private static let markdown: Self = .init(
        blockComments: [(start: "<!--", end: "-->")],
        quotes: [
            Quote(start: "```", end: "```", isMultiline: true, hasEscapes: false),
            Quote(start: "`", end: "`", hasEscapes: false),
            Quote(start: "**", end: "**", kind: .type),
        ],
        hasNumbers: false,
        hasHeadings: true,
    )

    private static let markup: Self = .init(
        blockComments: [(start: "<!--", end: "-->")],
        quotes: [
            Quote(start: "\"", end: "\"", isMultiline: true, hasEscapes: false),
            Quote(start: "'", end: "'", isMultiline: true, hasEscapes: false),
        ],
        isMarkup: true,
    )

    private static let python: Self = .init(
        lineComments: ["#"],
        quotes: [
            Quote(start: "\"\"\"", end: "\"\"\"", isMultiline: true),
            Quote(start: "'''", end: "'''", isMultiline: true),
            Quote(start: "\"", end: "\""),
            Quote(start: "'", end: "'"),
        ],
        keywords: [
            "False", "None", "True", "and", "as", "assert", "async", "await", "break", "case", "class", "continue",
            "def", "del", "elif", "else", "except", "finally", "for", "from", "global", "if", "import", "in", "is",
            "lambda", "match", "nonlocal", "not", "or", "pass", "raise", "return", "self", "try", "while", "with",
            "yield",
        ],
        hasTypes: true,
        attributeMarks: "@",
    )

    private static let settings: Self = .init(
        lineComments: ["#", "//"],
        quotes: [Quote(start: "\"", end: "\""), Quote(start: "'", end: "'", hasEscapes: false)],
        hasApostrophes: true,
        keywords: ["NO", "YES", "false", "true"],
        keys: .quotedOrPlain(separator: UInt8(ascii: "=")),
    )

    private static let shell: Self = .init(
        lineComments: ["#"],
        quotes: [
            Quote(start: "\"", end: "\"", isMultiline: true),
            Quote(start: "'", end: "'", isMultiline: true, hasEscapes: false),
        ],
        hasApostrophes: true,
        keywords: [
            "break", "case", "continue", "do", "done", "elif", "else", "end", "esac", "exec", "exit", "export", "fi",
            "for", "function", "if", "in", "local", "readonly", "return", "set", "shift", "source", "then", "trap",
            "unset", "until", "while",
        ],
    )

    private static let strings: Self = .init(
        lineComments: ["//"],
        blockComments: [(start: "/*", end: "*/")],
        quotes: [Quote(start: "\"", end: "\"", isMultiline: true)],
        keys: .quoted(separator: UInt8(ascii: "=")),
    )

    private static let swift: Self = .init(
        lineComments: ["//"],
        blockComments: [(start: "/*", end: "*/")],
        quotes: [
            Quote(start: "#\"\"\"", end: "\"\"\"#", isMultiline: true, hasEscapes: false, interpolation: "\\#("),
            Quote(start: "#\"", end: "\"#", hasEscapes: false, interpolation: "\\#("),
            Quote(start: "\"\"\"", end: "\"\"\"", isMultiline: true, interpolation: "\\("),
            Quote(start: "\"", end: "\"", interpolation: "\\("),
            // A name with spaces, such as the one of a test, can contain keywords.
            Quote(start: "`", end: "`", kind: .plain),
        ],
        keywords: [
            "Any", "Self", "actor", "any", "as", "associatedtype", "async", "await", "borrowing", "break", "case",
            "catch", "class", "consuming", "continue", "convenience", "default", "defer", "deinit", "didSet", "do",
            "each", "else", "enum", "extension", "fallthrough", "false", "fileprivate", "final", "for", "func", "get",
            "guard", "if", "import", "in", "indirect", "init", "inout", "internal", "is", "isolated", "lazy", "let",
            "macro", "mutating", "nil", "nonisolated", "nonmutating", "override", "package", "private", "protocol",
            "public", "repeat", "required", "rethrows", "return", "self", "sending", "set", "some", "static", "struct",
            "subscript", "super", "switch", "throw", "throws", "true", "try", "typealias", "unowned", "var", "weak",
            "where", "while", "willSet",
        ],
        hasKeywordLabels: true,
        hasTypes: true,
        attributeMarks: "@#",
    )

    private static let yaml: Self = .init(
        lineComments: ["#"],
        quotes: [Quote(start: "\"", end: "\""), Quote(start: "'", end: "'", hasEscapes: false)],
        hasApostrophes: true,
        keywords: ["false", "null", "true"],
        keys: .quotedOrPlain(separator: UInt8(ascii: ":")),
    )
}
