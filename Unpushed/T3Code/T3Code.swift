//
//  T3Code.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation

nonisolated enum T3Code {
    struct Failure: Error {
        let output: String
    }

    static func open(_ directory: URL, environment: [String: String]) async throws {
        let command: URL = .homeDirectory.appending(path: ".t3/bin/t3")
        let output: ProcessRunner.Output = try await ProcessRunner.run(
            [command.path(percentEncoded: false), "app", directory.path(percentEncoded: false)],
            in: directory,
            environment: environment,
            // T3 Code itself gives up after 17 seconds.
            timeLimit: .seconds(30),
        )
        guard output.status == 0 else {
            throw Failure(output: String(gitOutput: output.standardError))
        }
    }
}
