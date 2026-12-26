//
//  ProcessRunnerTests.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation
import Testing

struct ProcessRunnerTests {
    /// `set -m` gives the child a process group of its own, as SwiftPM does with the process that runs the tests.
    @Test(arguments: ["", "set -m; "])
    func `stops a command and its children at the time limit`(setup: String) async throws {
        let marker: URL = .temporaryDirectory.appending(path: UUID().uuidString)
        await #expect(throws: ProcessRunner.TimedOut.self) {
            try await self.run(
                "\(setup)(sleep 3; touch '\(marker.path(percentEncoded: false))') & wait",
                timeLimit: .seconds(1),
            )
        }
        try await Task.sleep(for: .seconds(3))
        #expect(!FileManager.default.fileExists(atPath: marker.path(percentEncoded: false)))
    }

    @Test
    func `stops when its task is cancelled`() async {
        let task: Task<ProcessRunner.Output, any Error> = .init { try await self.run("sleep 30", timeLimit: .unlimited)
        }
        try? await Task.sleep(for: .milliseconds(300))
        task.cancel()
        await #expect(throws: CancellationError.self) {
            try await task.value
        }
    }

    @Test
    func `does not wait for a background process holding the output`() async throws {
        let start: ContinuousClock.Instant = .now
        let output: ProcessRunner.Output = try await self.run("sleep 30 & echo done", timeLimit: .unlimited)
        #expect(String(gitOutput: output.standardOutput) == "done\n")
        // On a busy Mac, starting the command alone can take several seconds.
        #expect(start.duration(to: .now) < .seconds(20))
    }

    @Test
    func `reads the shell environment after startup output`() {
        #expect(LoginShell.parse(Data("PATH=/bin\0A=b=c\0".utf8)) == ["A": "b=c"])
        #expect(LoginShell.parse(Data("Welcome!\n\0PATH=/bin\0A=b=c\0".utf8)) == ["PATH": "/bin", "A": "b=c"])
        #expect(LoginShell.parse(Data("\0PATH=/bin\0".utf8)) == ["PATH": "/bin"])
    }

    private func run(_ script: String, timeLimit: ProcessRunner.TimeLimit) async throws -> ProcessRunner.Output {
        try await ProcessRunner.run(
            ["/bin/sh", "-c", script],
            in: .temporaryDirectory,
            environment: ["PATH": "/usr/bin:/bin"],
            timeLimit: timeLimit,
        )
    }
}
