//
//  PushRunTests.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation
import Testing

// Lefthook indents with two spaces.
// swiftlint:disable indentation_width
struct PushRunTests {
    @Test
    func `follows the checks while lefthook runs them`() {
        let run: PushRun = self.run(checks: ["railway-config", "tests"])
        #expect(run.checks.map(\.state) == [.waiting, .waiting])

        run.append(Data("› lefthook v2.3.3 · pre-push\n\n│ railway-config\n".utf8))
        #expect(self.isRunning(run.checks[0].state))
        #expect(run.latestLine.isEmpty)

        run.append(Data("  up to date\n  │ tests\n  [1 / 2] Compi".utf8))
        #expect(run.checks[0].state == .ended)
        #expect(self.isRunning(run.checks[1].state))
        #expect(run.upload == .waiting)

        run.append(Data("ling\n".utf8))
        #expect(run.latestLine == "[1 / 2] Compiling")

        run.append(Data("""
              \u{1B}[38;2;56;56;56m────\u{1B}[m
            ✓ 2 passed · 9.01s
              ✓ railway-config  · 57ms\u{20}
              ✓ tests           · 8.66s

            """.utf8))
        #expect(run.checks.map(\.state) == [.passed, .passed])
        #expect(run.checks.map(\.duration) == ["57ms", "8.66s"])
        #expect(self.isRunning(run.upload))
        #expect(run.log.contains("  ────"))

        run.finish(.succeeded)
        #expect(run.upload == .passed)
    }

    @Test
    func `tells skipped checks from passed ones`() {
        let run: PushRun = self.run(checks: ["railway-config", "tests"])
        run.append(Data("""
            ○ 1 skipped · 1 passed · 288ms
              ✓ railway-config  · 57ms
              ○ tests           · no matching push files

            """.utf8))
        #expect(run.checks.map(\.state) == [.passed, .skipped])
        #expect(run.checks.map(\.duration) == ["57ms", nil])
        #expect(self.isRunning(run.upload))

        run.finish(.succeeded)
        #expect(run.checks.map(\.state) == [.passed, .skipped])

        // Lefthook does not list the checks when it skips the whole hook.
        let withoutHook: PushRun = self.run(checks: ["tests"])
        withoutHook.finish(.succeeded)
        #expect(withoutHook.checks.map(\.state) == [.skipped])
    }

    @Test
    func `finds what went wrong in the output`() {
        let run: PushRun = self.run(checks: ["tests"])
        run.append(Data("""
            │ tests
              Test "is the answer" recorded an issue at DemoTests.swift:4:85: Expectation failed: answer() == 42
              Test "is the answer" failed after 2.098 seconds with 1 issue.
              /Demo/Old.swift:12: error: -[OldTests testAnswer] : XCTAssertEqual failed
              ✗ tests · 8.66s
            error: failed to push some refs to 'https://github.com/RiviaCorp/Demo.git'
            """.utf8))
        run.finish(.failed(Problem(title: "Could not push Demo", details: "")))

        #expect(run.checks.map(\.state) == [.failed])
        #expect(run.upload == .waiting)
        #expect(run.failures == [
            #"Test "is the answer" recorded an issue at DemoTests.swift:4:85: Expectation failed: answer() == 42"#,
            "/Demo/Old.swift:12: error: -[OldTests testAnswer] : XCTAssertEqual failed",
        ])
        // The last line had no line break.
        #expect(run.log.last?.hasPrefix("error: failed to push") == true)
    }

    @Test
    func `leaves out what repeats a compiler error`() {
        let run: PushRun = self.run(checks: ["tests"])
        run.append(Data("""
            │ tests
              error: SwiftCompile normal arm64 /Demo/Demo.swift failed with a nonzero exit code. Command line: cd /Demo
              /Demo/Demo.swift:4:23: error: cannot find 'missing' in scope
              2 | }
              4 | public func other() { missing() }
                |                       `- error: cannot find 'missing' in scope
              Swift/ContiguousArrayBuffer.swift:695: Fatal error: Index out of range
              error: Build failed
              error: fatalError

            """.utf8))

        #expect(run.failures == [
            "/Demo/Demo.swift:4:23: error: cannot find 'missing' in scope",
            "Swift/ContiguousArrayBuffer.swift:695: Fatal error: Index out of range",
        ])
    }

    /// Someone can push the same commits from a terminal while a check runs. Git then has nothing left to do.
    @Test
    func `does not claim that a check passed without its result`() {
        let run: PushRun = self.run(checks: ["tests"])
        run.append(Data("│ tests\n".utf8))
        run.finish(.succeeded)

        #expect(run.checks.map(\.state) == [.ended])
    }

    @Test
    func `stops the running check when the push is stopped`() {
        let run: PushRun = self.run(checks: ["tests"])
        run.append(Data("│ tests\n".utf8))
        run.finish(.stopped)

        #expect(run.checks.map(\.state) == [.ended])
        #expect(run.upload == .waiting)
    }

    private func run(checks: [String]) -> PushRun {
        let run: PushRun = .init(
            projectID: URL(filePath: "/Demo"),
            commits: [],
            unpushed: [],
            destination: .branch("main"),
            threads: [],
        )
        run.expect(checks: checks)
        return run
    }

    private func isRunning(_ state: PushRun.Step.State) -> Bool {
        if case .running = state {
            true
        } else {
            false
        }
    }
}

// swiftlint:enable indentation_width
