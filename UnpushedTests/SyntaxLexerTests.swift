//
//  SyntaxLexerTests.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation
import Testing

struct SyntaxLexerTests {
    @Test
    func `colors Swift`() throws {
        #expect(try self.parts(of: "@State private var count: Int = 0x1F // Why", in: "a.swift") == [
            "attribute @State", "keyword private", "keyword var", "type Int", "number 0x1F", "comment // Why",
        ])
        #expect(try self.parts(of: "case nil: return 1...3", in: "a.swift") == [
            "keyword case", "keyword nil", "keyword return", "number 1", "number 3",
        ])
        #expect(try self.parts(of: "case .a, nil: b(true)", in: "a.swift") == [
            "keyword case",
            "keyword nil",
            "keyword true",
        ])
        // Keywords as argument labels, as members and in names with spaces.
        #expect(try self.parts(of: "wait(for: x, in: .default) + `runs for a while`()", in: "a.swift").isEmpty)
    }

    @Test
    func `colors code inside Swift strings`() throws {
        #expect(try self.parts(of: #"let a = "x \(b ? "y" : f(["z": nil])) \"w\"" + c"#, in: "a.swift") == [
            "keyword let", #"string "x \("#, #"string "y""#, #"string "z""#, "keyword nil", #"string  \"w\"""#,
        ])
        #expect(try self.parts(of: ##"#"a\(b"c\#(nil)"# + nil"##, in: "a.swift") == [
            ##"string #"a\(b"c\#("##, "keyword nil", ##"string "#"##, "keyword nil",
        ])
    }

    @Test
    func `continues strings and comments on the next line`() throws {
        let text: String = #"""
            let a = """
            for "b"
            """ /* if
            let */ let
            """#
        #expect(try self.parts(of: text, in: "a.swift") == [
            "keyword let", #"string """"#, #"string for "b""#, #"string """"#, "comment /* if", "comment let */",
            "keyword let",
        ])
        // The lexer can meet syntax it does not know. The mistake then ends with the line.
        #expect(try self.parts(of: "let a = \"b\nlet c", in: "a.swift") == [
            "keyword let", "string \"b", "keyword let",
        ])
    }

    @Test(arguments: [
        ("a.json", #"{ "a": ["b", 1, true] }"#, [#"key "a""#, #"string "b""#, "number 1", "keyword true"]),
        ("a.yml", "  - uses: a/b@1 # c", ["key uses", "number 1", "comment # c"]),
        ("a.yml", "url: https://x.y/#z don't", ["key url"]),
        ("a.strings", #""a = b" = "c"; // d"#, [#"key "a = b""#, #"string "c""#, "comment // d"]),
        ("a.sh", #"if [ $# = 1 ]; then echo "it's"; fi"#, [
            "keyword if", "number 1", "keyword then", #"string "it's""#, "keyword fi",
        ]),
        ("a.sh", #"cd "$(dirname "$0")/.." # don't"#, [
            #"string "$(dirname ""#, #"string ")/..""#, "comment # don't",
        ]),
        ("a.py", "else: f(self, x=None)", ["keyword else", "keyword self", "keyword None"]),
        ("a.py", "def f(): return '''x'''", ["keyword def", "keyword return", "string '''x'''"]),
        ("a.ts", "const a = `b ${c ? 1 : `d`} e`", [
            "keyword const", "string `b ${", "number 1", "string `d`", "string  e`",
        ]),
        ("a.html", #"it's <a href="b">c</a> <!-- d -->"#, [
            "keyword <a", "attribute href", #"string "b""#, "keyword >", "keyword </a>", "comment <!-- d -->",
        ]),
        ("a.css", "a:hover { color: #fff; }", ["attribute #fff"]),
        ("a.md", "Use `for` **now**, don't", ["string `for`", "type **now**"]),
        ("a.md", "# Title 1", ["keyword # Title 1"]),
        ("ci/Dockerfile.in", "FROM swift:6 AS build", ["keyword FROM", "number 6", "keyword AS"]),
        (".env.example", "KEY=1", ["key KEY", "number 1"]),
    ])
    func `colors the other languages`(path: String, line: String, parts: [String]) throws {
        #expect(try self.parts(of: line, in: path) == parts)
    }

    @Test
    func `leaves unknown files without colors`() {
        #expect(SyntaxLexer(path: "LICENSE") == nil)
    }

    /// Everything that has a color.
    private func parts(of text: String, in path: String) throws -> [String] {
        var lexer: SyntaxLexer = try #require(SyntaxLexer(path: path))
        return text.components(separatedBy: "\n").flatMap { line in
            let tokens: [SyntaxToken] = lexer.tokens(in: line)
            #expect(tokens.map(\.text).joined() == line)
            return tokens.filter { $0.kind != .plain }.map { "\($0.kind) \($0.text)" }
        }
    }
}
