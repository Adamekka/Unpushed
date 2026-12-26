//
//  PushRun.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation
import Observation

// MARK: - PushRun

/// One push or release, from the click to its result, with the checks that run before it.
@Observable
final class PushRun {
    enum Destination: Equatable {
        case branch(String)
        case prod
    }

    enum State {
        case failed(Problem)
        case running
        /// GitHub did not get the commits.
        case stopped
        case succeeded
    }

    struct Step: Identifiable {
        enum State: Equatable {
            /// It is over, but its result is not known. Lefthook tells the results only after the last check.
            case ended
            case failed
            case passed
            case running(since: Date)
            /// Lefthook had nothing to check, for example because everything is on another branch on GitHub already.
            case skipped
            case waiting
        }

        let name: String
        var state: State = .waiting
        /// How long it took, as lefthook prints it. `nil` until lefthook says so.
        var duration: String? = nil

        var id: String {
            self.name
        }
    }

    /// Lines that look like an error but only repeat one, or say that there was one.
    private nonisolated static let repetitions: [String] = [
        "`- error: ",
        "error: Build failed",
        "error: failed to push",
        "error: fatalError",
        "failed with a nonzero exit code. Command line:",
    ]
    /// Lefthook prints this before the name of a check when it starts.
    private static let checkPrefix: String = "│ "

    let projectID: Project.ID
    let commits: [Commit]
    /// Everything that was unpushed when it started. The user could read all of that.
    let unpushed: [Commit]
    let destination: Destination
    /// The threads that made the commits. Empty for a release.
    let threads: [T3Thread]
    private(set) var state: State = .running
    private(set) var checks: [Step] = []
    /// When the last check was done. Without checks the transfer starts right away.
    private var uploadStartedAt: Date
    /// Everything Git and the checks printed.
    private(set) var log: [String] = []
    /// The part of the last line that has not ended yet.
    @ObservationIgnored private var unfinishedLine: Data = .init()

    init(projectID: Project.ID, commits: [Commit], unpushed: [Commit], destination: Destination, threads: [T3Thread]) {
        self.projectID = projectID
        self.commits = commits
        self.unpushed = unpushed
        self.destination = destination
        self.threads = threads
        self.uploadStartedAt = .now
    }

    /// The lines that say what went wrong, which are hard to find among thousands of others.
    var failures: [String] {
        self.log.filter(Self.isFailure).map { $0.trimmingCharacters(in: .whitespaces) }
    }

    var isFailed: Bool {
        if case .failed = self.state {
            true
        } else {
            false
        }
    }

    /// The newest line with something to say. Empty right after a check starts.
    var latestLine: String {
        let line: String? = self.log
            .lazy
            .reversed()
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty }
        return line.flatMap { $0.hasPrefix(Self.checkPrefix) ? nil : $0 } ?? ""
    }

    /// The transfer itself, which starts after the last check.
    var upload: Step.State {
        switch self.state {
            case .failed:
                self.checks.contains { $0.state == .failed } ? .waiting : .failed

            case .running:
                self.checks
                    .allSatisfy { $0.state == .passed || $0.state == .skipped } ? .running(
                        since: self.uploadStartedAt,
                    ) :
                    .waiting

            case .stopped:
                .waiting

            case .succeeded:
                .passed
        }
    }

    /// Recognizes compiler errors, failed expectations of Swift Testing and XCTest, and branches GitHub refused, which
    /// Git marks with "! [rejected]" or "! [remote rejected]".
    nonisolated static func isFailure(_ line: String) -> Bool {
        (line.contains("error: ") || line.contains(" recorded an issue ") || line.contains("rejected] "))
            && !self.repetitions.contains { line.contains($0) }
    }

    // MARK: - Changes

    func expect(checks names: [String]) {
        self.checks = names.map { Step(name: $0) }
    }

    func append(_ output: Data) {
        self.unfinishedLine.append(output)
        guard let end: Data.Index = self.unfinishedLine.lastIndex(of: UInt8(ascii: "\n")) else {
            return
        }

        let finished: Data = self.unfinishedLine[..<end]
        self.unfinishedLine = Data(self.unfinishedLine[self.unfinishedLine.index(after: end)...])
        self.append(lines: finished)
    }

    func finish(_ state: State) {
        if !self.unfinishedLine.isEmpty {
            self.append(lines: self.unfinishedLine)
            self.unfinishedLine = Data()
        }
        self.state = state
        for index in self.checks.indices {
            switch (state, self.checks[index].state) {
                case (.succeeded, .waiting):
                    // It never started, for example because the whole hook was skipped. That is not a pass.
                    self.checks[index].state = .skipped

                case (_, .running):
                    self.checks[index].state = .ended

                case (_, .ended), (_, .failed), (_, .passed), (_, .skipped), (_, .waiting):
                    break
            }
        }
    }

    private func append(lines data: Data) {
        let lines: [String] = data
            .split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false)
            .map { String(gitOutput: $0).withoutTerminalStyles }
        self.log += lines
        for line in lines {
            self.readProgress(line.trimmingCharacters(in: .whitespaces))
        }
    }

    /// Lefthook prints "│ tests" when a check starts. At the end it prints "✓ tests · 8.66s", "✗ tests · 8.66s" or
    /// "○ tests · no matching push files" for each.
    private func readProgress(_ line: String) {
        if
            let match: Regex<(Substring, Substring, Substring, Substring)>.Match = line
                .wholeMatch(of: /(✓|✗|○) (.+?)\s+· (.+)/),
            let index: Int = self.checks.firstIndex(where: { $0.name == match.output.2 })
        {
            if match.output.1 == "○" {
                self.checks[index].state = .skipped
            } else {
                self.checks[index].state = match.output.1 == "✓" ? .passed : .failed
                self.checks[index].duration = String(match.output.3)
            }
            self.uploadStartedAt = .now
        } else if
            line.hasPrefix(Self.checkPrefix),
            let index: Int = self.checks.firstIndex(where: { $0.name == line.dropFirst(Self.checkPrefix.count) })
        {
            for other in self.checks.indices {
                if case .running = self.checks[other].state {
                    self.checks[other].state = .ended
                }
            }
            self.checks[index].state = .running(since: .now)
        }
    }
}

// MARK: nonisolated

extension PushRun: nonisolated Hashable {
    nonisolated static func == (first: PushRun, second: PushRun) -> Bool {
        first === second
    }

    nonisolated func hash(into hasher: inout Hasher) {
        hasher.combine(ObjectIdentifier(self))
    }
}
