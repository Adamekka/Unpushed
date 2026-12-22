//
//  Lefthook.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation

/// The hook manager the organization's repositories run their tests with before a push.
nonisolated enum Lefthook {
    enum Purpose {
        case push
        /// Runs every check except the tests, which ran when the commits were pushed to staging.
        case release
    }

    struct Unreadable: Error {
        let output: String
    }

    private struct Configuration: Decodable {
        struct Hook: Decodable {
            struct Command: Decodable {}

            let commands: [String: Command]?
        }

        enum CodingKeys: String, CodingKey {
            case prePush = "pre-push"
        }

        let prePush: Hook?
    }

    private static let fileName: String = "lefthook.yml"

    static func isUsed(in directory: URL) -> Bool {
        FileManager.default.fileExists(atPath: directory.appending(path: self.fileName).path(percentEncoded: false))
    }

    /// The names of the commands a push runs, in the order they run.
    static func prePushCommands(in directory: URL, environment: [String: String]) async throws -> [String] {
        let output: ProcessRunner.Output = try await ProcessRunner.run(
            ["lefthook", "dump", "--format", "json"],
            in: directory,
            environment: environment,
            timeLimit: .seconds(10),
        )
        guard output.status == 0 else {
            throw Unreadable(output: String(gitOutput: output.standardError))
        }

        let configuration: Configuration = try JSONDecoder().decode(Configuration.self, from: output.standardOutput)
        // Lefthook orders commands by name.
        return configuration.prePush?.commands?.keys.sorted() ?? []
    }

    /// Runs `body` with the environment that makes lefthook print the output of a command while it runs.
    ///
    /// By default it holds the output back until the command ends, which takes minutes for tests. Only its
    /// configuration can change that, so this adds a line to the repository's own without touching the repository.
    static func withLiveOutput(
        for purpose: Purpose,
        _ body: ([String: String]) async throws -> Void,
    )
        async throws
    {
        let directory: URL = .temporaryDirectory.appending(path: "Unpushed-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let configuration: URL = directory.appending(path: self.fileName)
        var environment: [String: String] = [
            "LEFTHOOK_CONFIG": configuration.path(percentEncoded: false),
            // The changed configuration would make lefthook install its hooks again.
            "LEFTHOOK_NO_AUTO_INSTALL": "1",
        ]
        let hookSettings: String
        switch purpose {
            case .push:
                hookSettings = "{follow: true}"

            case .release:
                // Lefthook treats the name of a command as one of its tags.
                hookSettings = "{follow: true, exclude_tags: [tests]}"
                // Lefthook skips all checks when the checked-out branch has nothing new for GitHub, which is usual
                // for a release. Only `--force` prevents that, and the installed hooks take it only through this
                // variable.
                let forced: URL = directory.appending(path: "lefthook")
                try Data("#!/bin/sh\nexec lefthook \"$@\" --force\n".utf8).write(to: forced)
                try FileManager.default.setAttributes(
                    [.posixPermissions: 0o700],
                    ofItemAtPath: forced.path(percentEncoded: false),
                )
                environment["LEFTHOOK_BIN"] = forced.path(percentEncoded: false)
        }
        try Data("extends: [\(self.fileName)]\npre-push: \(hookSettings)\n".utf8).write(to: configuration)

        try await body(environment)
    }
}
