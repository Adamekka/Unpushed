//
//  T3Code.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import AppKit
import Synchronization

nonisolated enum T3Code {
    struct Failure: Error {
        let output: String
    }

    /// T3 Code is closed or still starting, so none of its agents work.
    struct NotRunning: Error {}

    /// The makers of commits that will not change anymore. Finding them can take T3 Code's database seconds.
    ///
    /// The SHA alone is not enough. The same commit can be in two clones, and the makers depend on the clone.
    private static let knownMakers: Mutex<[Commit: Set<T3Thread.ID>]> = .init([:])

    static func open(_ directory: URL, environment: [String: String]) async throws {
        // T3 Code itself gives up after 17 seconds.
        try await self.run(
            ["app", directory.path(percentEncoded: false)],
            in: directory,
            environment: environment,
            timeLimit: .seconds(30),
        )
    }

    static func open(_ thread: T3Thread) async throws {
        guard let url: URL = self.appLink(to: thread) else {
            throw Failure(output: "T3 Code gave an address the app cannot open:\n\(thread.link.absoluteString)")
        }

        try await NSWorkspace.shared.open(url, configuration: .init())
    }

    /// The same address as the thread's page on the website, but T3 Code's app opens it instead of the browser.
    static func appLink(to thread: T3Thread) -> URL? {
        guard
            let path: String = URLComponents(url: thread.link, resolvingAgainstBaseURL: true)?.percentEncodedPath,
            path.hasPrefix("/threads/") else
        {
            return nil
        }

        return URL(string: "t3code:/\(path)")
    }

    /// Finds the threads whose agents made the commits. A commit no agent made has none.
    static func threads(
        thatMade commits: [Commit],
        environment: [String: String],
    )
        async throws -> [Commit: [T3Thread]]
    {
        var makers: [Commit: Set<T3Thread.ID>] = self.knownMakers.withLock { known in
            commits.reduce(into: [:]) { $0[$1] = known[$1] }
        }
        let database: T3Database = try .current()
        let findings: [Commit: T3Database.Finding] = try await database
            .makers(of: commits.filter { makers[$0] == nil })
        for commit in commits {
            guard let finding: T3Database.Finding = findings[commit] else {
                continue
            }

            makers[commit] = finding.makers
            // The command that made a new commit can still be running, and then its output is missing.
            if finding.isCertain || commit.date.timeIntervalSinceNow < -3600 {
                self.knownMakers.withLock { $0[commit] = finding.makers }
            }
        }
        let threads: [T3Thread.ID: T3Thread] = try await self.threads(
            Set(makers.values.joined()),
            projects: database.projects(ofOpen:),
        ) { project in
            let output: Data = try await self.run(
                ["thread", "list", "--json", "--project", project.id],
                in: .homeDirectory,
                environment: environment,
                // At launch on a busy Mac, all projects ask at once, and then this takes about 10 seconds.
                timeLimit: .seconds(30),
            )
            return try JSONDecoder().decode([T3Thread].self, from: output, configuration: project)
        }
        return makers.mapValues { makers in
            makers.compactMap { threads[$0] }.sorted { ($0.title, $0.id) < ($1.title, $1.id) }
        }
    }

    /// Leaves out archived and deleted threads. Their work is over.
    ///
    /// T3 Code reads the list of a project in pages, the last changed thread first. A thread that changes in between
    /// can be missing, and its unfinished work must not look finished. T3 Code can also show a single thread. For one
    /// that was stopped, it then searches everything the agent did for the reason, which can take over 10 seconds.
    static func threads(
        _ ids: Set<T3Thread.ID>,
        projects: @Sendable (Set<T3Thread.ID>) async throws -> [T3Thread.ID: T3Project],
        list: @escaping @Sendable (T3Project) async throws -> [T3Thread],
    )
        async throws -> [T3Thread.ID: T3Thread]
    {
        var threads: [T3Thread.ID: T3Thread] = [:]
        var missing: [T3Thread.ID: T3Project] = try await projects(ids)
        for _ in 1 ... 3 where !missing.isEmpty {
            for listed in try await Array(Set(missing.values)).concurrentMap(limit: 4, list) {
                // A thread that changed in between can also be listed twice. The later page is newer.
                threads.merge(listed.map { ($0.id, $0) }) { _, later in later }
            }
            missing = try await projects(Set(missing.keys.filter { threads[$0] == nil }))
        }
        guard missing.isEmpty else {
            throw Failure(output: "T3 Code does not list a thread that is not archived.")
        }

        return threads
    }

    @discardableResult
    private static func run(
        _ arguments: [String],
        in directory: URL,
        environment: [String: String],
        timeLimit: ProcessRunner.TimeLimit,
    )
        async throws -> Data
    {
        let command: URL = .homeDirectory.appending(path: ".t3/bin/t3")
        let output: ProcessRunner.Output = try await ProcessRunner.run(
            [command.path(percentEncoded: false)] + arguments,
            in: directory,
            environment: environment,
            timeLimit: timeLimit,
        )
        guard output.status == 0 else {
            let reason: String = .init(gitOutput: output.standardError)
            // The command has no other sign for this.
            if reason.hasPrefix("No running T3 Code server") {
                throw NotRunning()
            }
            throw Failure(output: reason)
        }

        return output.standardOutput
    }
}
