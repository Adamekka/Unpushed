//
//  ProcessRunner.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation
import Synchronization

nonisolated enum ProcessRunner {
    struct Output {
        let status: Int32
        let standardOutput: Data
        let standardError: Data
    }

    enum TimeLimit {
        case seconds(Int)
        case unlimited
    }

    struct TimedOut: Error {}

    /// Runs `arguments[0]`, looked up in the `PATH` of `environment`, and waits for it to exit.
    @concurrent
    static func run(
        _ arguments: [String],
        in directory: URL,
        environment: [String: String],
        timeLimit: TimeLimit,
    )
        async throws -> Output
    {
        try await self.withOutputDirectory { outputDirectory in
            let standardOutput: URL = outputDirectory.appending(path: "stdout")
            let standardError: URL = outputDirectory.appending(path: "stderr")
            let status: Int32 = try await self.launch(
                arguments,
                in: directory,
                environment: environment,
                timeLimit: timeLimit,
                standardOutput: self.createFile(at: standardOutput),
                standardError: self.createFile(at: standardError),
            )
            return try Output(
                status: status,
                standardOutput: Data(contentsOf: standardOutput),
                standardError: Data(contentsOf: standardError),
            )
        }
    }

    /// Runs a command without a time limit and passes on what it prints while it runs, both streams in one.
    @concurrent
    static func stream(
        _ arguments: [String],
        in directory: URL,
        environment: [String: String],
        onOutput: @escaping @Sendable (Data) async -> Void,
    )
        async throws -> Int32
    {
        try await self.withOutputDirectory { outputDirectory in
            let output: URL = outputDirectory.appending(path: "output")
            // One handle for both streams shares its position, so they cannot overwrite each other.
            let writer: FileHandle = try self.createFile(at: output)
            let reader: FileHandle = try .init(forReadingFrom: output)
            defer { try? reader.close() }

            @Sendable
            func passOn() async {
                if let data: Data = try? reader.readToEnd(), !data.isEmpty {
                    await onOutput(data)
                }
            }

            let polling: Task<Void, Never> = .init {
                while !Task.isCancelled {
                    await passOn()
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
            let result: Result<Int32, any Error>
            do {
                result = try await .success(self.launch(
                    arguments,
                    in: directory,
                    environment: environment,
                    timeLimit: .unlimited,
                    standardOutput: writer,
                    standardError: writer,
                ))
            } catch {
                result = .failure(error)
            }
            polling.cancel()
            await polling.value
            await passOn()
            return try result.get()
        }
    }

    /// Provides files instead of pipes: a hook can leave a background process holding the pipe open, and reading it to
    /// the end would then never finish even though Git has exited.
    private static func withOutputDirectory<Result>(_ body: (URL) async throws -> Result) async throws -> Result {
        try Task.checkCancellation()
        let outputDirectory: URL = .temporaryDirectory.appending(path: "Unpushed-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outputDirectory) }
        return try await body(outputDirectory)
    }

    private static func createFile(at url: URL) throws -> FileHandle {
        try Data().write(to: url)
        return try FileHandle(forWritingTo: url)
    }

    /// Returns the exit status.
    private static func launch(
        _ arguments: [String],
        in directory: URL,
        environment: [String: String],
        timeLimit: TimeLimit,
        standardOutput: FileHandle,
        standardError: FileHandle,
    )
        async throws -> Int32
    {
        defer {
            try? standardOutput.close()
            try? standardError.close()
        }

        let process: Process = .init()
        process.executableURL = URL(filePath: "/usr/bin/env")
        process.arguments = arguments
        process.currentDirectoryURL = directory
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = standardOutput
        process.standardError = standardError

        let didTimeOut: Mutex<Bool> = .init(false)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                process.terminationHandler = { _ in continuation.resume() }
                do {
                    try process.run()
                } catch {
                    process.terminationHandler = nil
                    continuation.resume(throwing: error)
                    return
                }

                // The cancellation handler does nothing when it fires before the launch.
                if Task.isCancelled {
                    self.stop(process)
                }
                if case let .seconds(seconds) = timeLimit {
                    DispatchQueue.global().asyncAfter(deadline: .now() + .seconds(seconds)) {
                        guard process.isRunning else {
                            return
                        }

                        didTimeOut.withLock { $0 = true }
                        self.stop(process)
                    }
                }
            }
        } onCancel: {
            self.stop(process)
        }

        try Task.checkCancellation()
        if didTimeOut.withLock({ $0 }) {
            throw TimedOut()
        }

        return process.terminationStatus
    }

    private static func stop(_ process: Process) {
        guard process.isRunning else {
            return
        }

        // SwiftPM runs tests in a process group of their own. They can only be found through their parents, and only
        // while those still run.
        let descendants: [pid_t] = self.descendants(of: process.processIdentifier)
        // Foundation starts every child as the leader of its own process group. Signalling the group also stops the
        // hooks Git started, including those whose parent has already ended.
        kill(-process.processIdentifier, SIGTERM)
        for descendant in descendants {
            kill(descendant, SIGTERM)
        }
    }

    private static func descendants(of parent: pid_t) -> [pid_t] {
        // Far more children than Git, a hook or SwiftPM start at once. Any others would only miss this signal.
        var children: [pid_t] = .init(repeating: 0, count: 1024)
        proc_listchildpids(parent, &children, Int32(children.count * MemoryLayout<pid_t>.stride))
        // Unused entries stay 0, which `kill` would take for this app's own group.
        return children.filter { $0 > 0 }.flatMap { [$0] + self.descendants(of: $0) }
    }
}
