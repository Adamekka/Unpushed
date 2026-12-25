//
//  Git.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation
import Synchronization

nonisolated struct Git: Equatable {
    let environment: [String: String]

    init(loginEnvironment: [String: String]) {
        self.environment = loginEnvironment.merging([
            // Reading status must not take the index lock an agent may need at the same moment.
            "GIT_OPTIONAL_LOCKS": "0",
            // There is no terminal to answer in, so fail instead of waiting for a password forever.
            "GIT_TERMINAL_PROMPT": "0",
        ]) { $1 }
    }

    @discardableResult
    func run(_ arguments: [String], in directory: URL, timeLimit: ProcessRunner.TimeLimit) async throws -> Data {
        try await self.run(arguments, in: directory, timeLimit: timeLimit, successStatuses: [0])
    }

    /// Runs a command that also exits with other statuses than 0 when nothing went wrong.
    func run(
        _ arguments: [String],
        in directory: URL,
        timeLimit: ProcessRunner.TimeLimit,
        successStatuses: Set<Int32>,
    )
        async throws -> Data
    {
        let command: String = "git " + arguments.joined(separator: " ")
        let output: ProcessRunner.Output
        do {
            output = try await ProcessRunner.run(
                ["git"] + arguments,
                in: directory,
                environment: self.environment,
                timeLimit: timeLimit,
            )
        } catch is ProcessRunner.TimedOut {
            throw GitFailure(command: command, output: "Operation timed out")
        }

        guard successStatuses.contains(output.status) else {
            // Hooks print to both streams, so keep both.
            let text: String = [output.standardError, output.standardOutput]
                .map { String(gitOutput: $0).trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: "\n\n")
            throw GitFailure(command: command, output: text)
        }

        return output.standardOutput
    }

    /// Runs a command that can take minutes and passes on what it and its hooks print.
    func stream(
        _ arguments: [String],
        in directory: URL,
        addingEnvironment additions: [String: String],
        onOutput: @escaping @Sendable (Data) async -> Void,
    )
        async throws
    {
        let output: Mutex<Data> = .init(Data())
        let status: Int32 = try await ProcessRunner.stream(
            ["git"] + arguments,
            in: directory,
            environment: self.environment.merging(additions) { $1 },
        ) { data in
            output.withLock { $0.append(data) }
            await onOutput(data)
        }
        guard status == 0 else {
            throw GitFailure(
                command: "git " + arguments.joined(separator: " "),
                output: String(gitOutput: output.withLock { $0 })
                    .withoutTerminalStyles
                    .trimmingCharacters(in: .whitespacesAndNewlines),
            )
        }
    }
}
