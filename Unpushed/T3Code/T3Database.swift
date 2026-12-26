//
//  T3Database.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation
import SQLite3

// MARK: - T3Database

/// Finds the threads that made commits. No command of T3 Code tells that, so this reads its internal database, which
/// an update of T3 Code can change. Everything else about a thread comes from T3 Code's command.
nonisolated struct T3Database {
    struct Failure: Error {
        let reason: String
    }

    struct Finding {
        /// The threads the user knows. Agents can start more threads for parts of their work, and T3 Code lists none of
        /// those.
        ///
        /// More than one when agents of several threads ran Git at the same moment. Empty when no agent did.
        let makers: Set<T3Thread.ID>
        /// Whether a command mentions the commit, which nothing can change anymore.
        let isCertain: Bool
    }

    /// One answer of an agent.
    private struct Run {
        let id: String
        let threadID: T3Thread.ID
        let start: String
        /// `nil` while the agent works.
        let end: String?
    }

    let file: URL

    /// The database of the installed T3 Code.
    static func current() throws -> Self {
        let directory: URL = .homeDirectory.appending(path: ".t3/userdata")
        let newest: URL? = try FileManager.default
            .contentsOfDirectory(at: directory, includingPropertiesForKeys: [.contentModificationDateKey])
            .filter { $0.lastPathComponent.wholeMatch(of: /state.*\.sqlite/) != nil }
            .max { try $0.modificationDate < $1.modificationDate }
        // T3 Code moved from an older file to this one before and left the old one behind. After another move, every
        // new commit would look as if no agent had made it.
        guard let newest, newest.lastPathComponent == "statev2.sqlite" else {
            throw Failure(reason: "T3 Code does not keep its threads in statev2.sqlite anymore.")
        }

        return Self(file: newest)
    }

    /// Finds the threads whose agents made the commits.
    @concurrent
    func makers(of commits: [Commit]) async throws -> [Commit.ID: Finding] {
        guard let earliest: Date = commits.flatMap({ [$0.authorDate, $0.date] }).min() else {
            return [:]
        }

        let database: OpaquePointer? = try self.connect()
        defer { sqlite3_close(database) }

        // The file has many gigabytes, and no index knows the times of the runs. So this reads them only once.
        let runs: [Run] = try Self.rows(
            of: """
                SELECT run_id, thread_id, requested_at, completed_at
                FROM orchestration_v2_projection_runs
                WHERE completed_at IS NULL OR completed_at >= ?1
                """,
            with: [Self.text(earliest)],
            in: database,
            until: { _ in false },
            transform: { row in
                try Run(
                    id: row.required(0),
                    threadID: row.required(1),
                    start: row.required(2),
                    end: row.optional(3),
                )
            },
        )

        func top(of threadID: T3Thread.ID) throws -> T3Thread.ID {
            let parents: [String] = try Self.rows(
                of: """
                    SELECT json_extract(payload_json, '$.lineage.parentThreadId')
                    FROM orchestration_v2_projection_threads
                    WHERE thread_id = ?1
                        AND json_extract(payload_json, '$.lineage.relationshipToParent') = 'subagent'
                    """,
                with: [threadID],
                in: database,
                until: { _ in false },
                transform: { row in try row.required(0) },
            )
            return try parents.first.map(top) ?? threadID
        }

        // The threads that worked in the project of the commit, as far as anything tells. `candidates` says whether
        // their command names it.
        func threadsInProject(of commit: Commit, among candidates: [T3Thread.ID: Bool]) throws -> Set<T3Thread.ID> {
            let naming: Set<T3Thread.ID> = .init(candidates.filter(\.value).keys)
            let own: Set<T3Thread.ID> = try Set(candidates.keys).filter { id in
                try Self.rows(
                    of: """
                        SELECT projects.workspace_root
                        FROM orchestration_v2_projection_threads AS threads
                        JOIN projection_projects AS projects ON projects.project_id = threads.project_id
                        WHERE threads.thread_id = ?1
                        """,
                    with: [id],
                    in: database,
                    until: { _ in false },
                    transform: { row in try URL(filePath: row.required(0), directoryHint: .isDirectory) },
                )
                .contains(commit.repository)
            }
            let both: Set<T3Thread.ID> = naming.intersection(own)
            return both.isEmpty ? naming.union(own) : both
        }

        func finding(for commit: Commit, at date: Date) throws -> Finding {
            // Git leaves out the fraction of the second, and T3 Code can record a command shortly after it started.
            let start: String = Self.text(date)
            let end: String = Self.text(date.addingTimeInterval(2))
            // The threads with such a command, and whether it also names the project.
            var mentioning: [T3Thread.ID: Bool] = [:]
            var committing: [T3Thread.ID: Bool] = [:]
            for run in runs where run.start <= end && run.end.map({ $0 >= start }) != false {
                try Task.checkCancellation()
                // The commands that were running at that time.
                let commands: [(isMentioning: Bool, input: String)] = try Self.rows(
                    of: """
                        SELECT instr(payload_json, ?3) > 0, json_extract(payload_json, '$.input'),
                            json_extract(payload_json, '$.startedAt')
                        FROM orchestration_v2_projection_turn_items
                        WHERE run_id = ?1 AND type = 'command_execution'
                            AND (updated_at >= ?2 OR status IN ('pending', 'running', 'waiting'))
                        ORDER BY ordinal
                        """,
                    with: [run.id, start, String(commit.id.prefix(7))],
                    in: database,
                    // They are in the order they started. Reading the rest of a long answer takes seconds.
                    until: { row in try row.required(2) > end },
                    transform: { row in try (row.required(0) == "1", row.optional(1) ?? "") },
                )
                for (isMentioning, input) in commands {
                    let isNaming: Bool = Self.names(commit.repository.lastPathComponent, in: input)
                    if isMentioning {
                        mentioning[run.threadID] = mentioning[run.threadID] == true || isNaming
                    }
                    if input.contains(/\b(am|cherry-pick|commit|merge|pull|rebase|revert)\b/) {
                        committing[run.threadID] = committing[run.threadID] == true || isNaming
                    }
                }
            }
            // Git usually prints the new commit. A quiet command only has the time and its name. Many agents work at
            // the
            // same moment, and a script for another project can have a word such as "merge" in it too.
            let candidates: [T3Thread.ID: Bool] = try .init(
                (mentioning.isEmpty ? committing : mentioning).map { id, isNaming in try (top(of: id), isNaming) },
            ) { $0 || $1 }
            let makers: Set<T3Thread.ID> = try threadsInProject(of: commit, among: candidates)
            return Finding(
                makers: makers.isEmpty && !mentioning.isEmpty ? Set(candidates.keys) : makers,
                isCertain: !mentioning.isEmpty,
            )
        }

        var findings: [Commit.ID: Finding] = [:]
        // A commit can be on several of the listed branches.
        for commit in commits where findings[commit.id] == nil {
            let last: Finding = try finding(for: commit, at: commit.date)
            // Without an agent at that time, something else rebased the commit, for example the user.
            findings[commit.id] = try last.makers.isEmpty && commit.authorDate != commit.date
                ? finding(for: commit, at: commit.authorDate)
                : last
        }
        return findings
    }

    /// Whether a command names the project, for example in a path. "Demo" is not in "Demo-Site".
    private static func names(_ project: String, in input: String) -> Bool {
        func isPartOfName(_ character: Character?) -> Bool {
            character.map { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" } ?? false
        }
        return input.ranges(of: project).contains { range in
            !isPartOfName(input[..<range.lowerBound].last) && !isPartOfName(input[range.upperBound...].first)
        }
    }

    /// Finds the projects of the threads that are neither archived nor deleted. Leaves out all others.
    @concurrent
    func projects(ofOpen threads: Set<T3Thread.ID>) async throws -> [T3Thread.ID: T3Project] {
        let database: OpaquePointer? = try self.connect()
        defer { sqlite3_close(database) }
        var projects: [T3Thread.ID: T3Project] = [:]
        for id in threads {
            projects[id] = try Self.rows(
                of: """
                    SELECT projects.project_id, projects.title, projects.workspace_root
                    FROM orchestration_v2_projection_threads AS threads
                    JOIN projection_projects AS projects ON projects.project_id = threads.project_id
                    WHERE threads.thread_id = ?1 AND threads.archived_at IS NULL AND threads.deleted_at IS NULL
                        AND projects.deleted_at IS NULL
                    """,
                with: [id],
                in: database,
                until: { _ in false },
                transform: { row in
                    try T3Project(
                        id: row.required(0),
                        name: row.required(1),
                        directory: URL(filePath: row.required(2), directoryHint: .isDirectory),
                    )
                },
            )
            .first
        }
        return projects
    }

    // MARK: - SQLite

    /// The caller closes the connection.
    private func connect() throws -> OpaquePointer? {
        var database: OpaquePointer? = nil
        let path: String = self.file.path(percentEncoded: false)
        guard sqlite3_open_v2(path, &database, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            // SQLite needs this even after a failure, and the reason is gone afterwards.
            defer { sqlite3_close(database) }
            throw Self.failure(in: database)
        }

        // T3 Code can be cleaning up the file.
        sqlite3_busy_timeout(database, 2000)
        return database
    }

    private struct Row {
        let statement: OpaquePointer?

        func optional(_ column: Int32) -> String? {
            sqlite3_column_text(self.statement, column).map { String(cString: $0) }
        }

        func required(_ column: Int32) throws -> String {
            guard let text: String = self.optional(column) else {
                throw Failure(reason: "T3 Code's database has an entry the app cannot read.")
            }

            return text
        }
    }

    private static func rows<Value>(
        of query: String,
        with values: [String],
        in database: OpaquePointer?,
        until isAfterLast: (Row) throws -> Bool,
        transform: (Row) throws -> Value,
    )
        throws -> [Value]
    {
        var statement: OpaquePointer? = nil
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(database, query, -1, &statement, nil) == SQLITE_OK else {
            // T3 Code removes the two files next to its database when it quits, and SQLite cannot read it without them.
            if sqlite3_errcode(database) == SQLITE_CANTOPEN {
                throw T3Code.NotRunning()
            }
            throw self.failure(in: database)
        }

        for (index, value) in values.enumerated() {
            // The last argument makes SQLite copy the text, which Swift releases right after the call.
            sqlite3_bind_text(
                statement,
                Int32(index + 1),
                value,
                -1,
                unsafeBitCast(-1, to: sqlite3_destructor_type.self),
            )
        }

        var result: [Value] = []
        while true {
            switch sqlite3_step(statement) {
                case SQLITE_DONE:
                    return result

                case SQLITE_ROW:
                    let row: Row = .init(statement: statement)
                    if try isAfterLast(row) {
                        return result
                    }
                    try result.append(transform(row))

                default:
                    throw self.failure(in: database)
            }
        }
    }

    /// The format of all times in the database, which sorts by time.
    private static func text(_ date: Date) -> String {
        date.formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
    }

    private static func failure(in database: OpaquePointer?) -> Failure {
        Failure(reason: "T3 Code's database cannot be read: \(String(cString: sqlite3_errmsg(database)))")
    }
}

private nonisolated extension URL {
    var modificationDate: Date {
        get throws {
            try self.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate ?? .distantPast
        }
    }
}
