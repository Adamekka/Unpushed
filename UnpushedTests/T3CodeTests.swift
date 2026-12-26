//
//  T3CodeTests.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation
import SQLite3
import Synchronization
import Testing

struct T3CodeTests {
    @Test
    func `reads threads`() throws {
        let project: T3Project = .init(id: "app", name: "App", directory: URL(filePath: "/App"))
        let list: Data = .init(
            """
            [
                {
                    "threadId": "mcp:launch:1", "title": "Fix the paywall", "status": "completed", "settled": false,
                    "link": "https://app.t3.codes/threads/env/mcp%3Alaunch%3A1", "waitingForInput": false,
                    "model": "claude-opus-5-6"
                },
                {
                    "threadId": "2", "title": "Review", "status": "running", "settled": false,
                    "link": "https://app.t3.codes/threads/env/2", "waitingForInput": false
                },
                {
                    "threadId": "3", "title": "From a newer T3 Code", "status": "daydreaming", "settled": false,
                    "link": "https://app.t3.codes/threads/env/3", "waitingForInput": false
                },
                {
                    "threadId": "4", "title": "Which color?", "status": "completed", "settled": false,
                    "link": "https://app.t3.codes/threads/env/4", "waitingForInput": true
                }
            ]
            """.utf8,
        )
        let threads: [T3Thread] = try JSONDecoder().decode([T3Thread].self, from: list, configuration: project)

        #expect(threads.map(\.title) == ["Fix the paywall", "Review", "From a newer T3 Code", "Which color?"])
        #expect(threads.map(\.project) == [project, project, project, project])
        #expect(threads.map(\.status) == [.completed, .running, .unknown, .completed])
        #expect(threads.map(\.isFinished) == [true, false, false, false])
        // T3 Code's app opens this address. An encoded id must stay encoded.
        #expect(T3Code.appLink(to: threads[0])?.absoluteString == "t3code://threads/env/mcp%3Alaunch%3A1")
    }

    @Test(arguments: [
        (T3Thread.Status.completed, false, isFinished: true, isWorking: false),
        (.failed, false, false, false),
        (.failed, true, true, false),
        (.interrupted, false, false, false),
        (.running, false, false, true),
        // The user settled it and then sent another message.
        (.running, true, false, true),
        (.unknown, false, false, true),
        (.unknown, true, true, false),
        (.waiting, false, false, false),
    ])
    func `knows when a thread is finished and when its agent works`(
        status: T3Thread.Status,
        isSettled: Bool,
        isFinished: Bool,
        isWorking: Bool,
    ) {
        let thread: T3Thread = .init(testing: "Thread", status, isSettled: isSettled)
        #expect(thread.isFinished == isFinished)
        #expect(thread.isWorking == isWorking)
    }

    @Test(arguments: [T3Thread.Status.running, .waiting, .failed, .unknown])
    func `does not wait for the orchestrator`(status: T3Thread.Status) {
        for title in ["ORCHESTRATOR", "The orchestrator of today"] {
            let thread: T3Thread = .init(testing: title, status, isSettled: false)
            #expect(thread.isFinished)
            #expect(!thread.isWorking)
        }
    }

    @Test
    func `counts an agent with an open question as working while it runs`() {
        for (status, isWorking) in [(T3Thread.Status.running, true), (.completed, false), (.waiting, false)] {
            let silent: T3Thread = .init(testing: "Thread", status, isSettled: false)
            let thread: T3Thread = .init(
                id: silent.id,
                project: silent.project,
                title: silent.title,
                link: silent.link,
                status: status,
                isSettled: false,
                isWaitingForInput: true,
            )
            #expect(thread.isWorking == isWorking)
            #expect(!thread.isFinished)
        }
    }

    @Test
    func `finds the threads that made commits`() async throws {
        let parent: TestDirectory = try .init()
        let file: URL = parent.url.appending(path: "state.sqlite")
        let start: Date = .init(timeIntervalSinceNow: -1000)
        func time(_ seconds: TimeInterval) -> String {
            (start + seconds).formatted(Date.ISO8601FormatStyle(includingFractionalSeconds: true))
        }
        func command(
            _ thread: String,
            _ input: String,
            _ output: String,
            from: TimeInterval,
            to: TimeInterval,
        )
            -> String
        {
            """
            INSERT INTO orchestration_v2_projection_turn_items VALUES (
                NULL, '\(thread)', 'command_execution', 'completed', '\(time(to))',
                json_object('startedAt', '\(time(from))', 'input', '\(input)', 'output', '\(output)')
            );
            """
        }
        // Only the columns the app reads.
        let sql: String = """
            CREATE TABLE orchestration_v2_projection_threads (thread_id, project_id, payload_json);
            CREATE TABLE projection_projects (project_id, workspace_root);
            CREATE TABLE orchestration_v2_projection_runs (run_id, thread_id, requested_at, completed_at);
            CREATE TABLE orchestration_v2_projection_turn_items
                (ordinal INTEGER PRIMARY KEY, run_id, type, status, updated_at, payload_json);
            INSERT INTO projection_projects VALUES ('app', '/Coding/App'), ('other', '/Coding/Other');
            INSERT INTO orchestration_v2_projection_threads VALUES
                ('A', 'app', '{"lineage": {"parentThreadId": null, "relationshipToParent": null}}'),
                ('B', 'other', '{"lineage": {"parentThreadId": "A", "relationshipToParent": "fork"}}'),
                ('Helper', 'app', '{"lineage": {"parentThreadId": "A", "relationshipToParent": "subagent"}}'),
                ('Helper of Helper', 'app',
                    '{"lineage": {"parentThreadId": "Helper", "relationshipToParent": "subagent"}}');
            INSERT INTO orchestration_v2_projection_threads VALUES ('C', 'other', '{}');
            INSERT INTO orchestration_v2_projection_runs VALUES
                ('C', 'C', '\(time(0))', '\(time(500))'),
                ('A', 'A', '\(time(0))', '\(time(500))'), ('B', 'B', '\(time(0))', NULL),
                ('Helper of Helper', 'Helper of Helper', '\(time(600))', '\(time(700))');
            \(command("A", "git commit -m one", "[main 1111111] one", from: 9, to: 11))
            \(command("B", "git commit -m other", "[main 9999999] other", from: 9, to: 11))
            \(command("B", "git log", "1111111 one", from: 20, to: 21))
            \(command("B", "cd /Coding/App && git commit --quiet", "", from: 100, to: 102))
            \(command("A", "swift test", "", from: 99, to: 200))
            -- Quiet commands of two threads at the same moment, in this order: only the thread is of the project, only
            -- the command names it, both say the same thread, nothing tells them apart, and none worked in the project.
            \(command("A", "git rebase", "", from: 210, to: 212))
            \(command("B", "cd /Coding/App-Site && git rebase", "", from: 210, to: 212))
            \(command("A", "git rebase", "", from: 220, to: 222))
            \(command("B", "cd /Coding/App && git rebase", "", from: 220, to: 222))
            \(command("A", "cd /Coding/App && git rebase", "", from: 230, to: 232))
            \(command("B", "git -C ../App log; git merge", "", from: 230, to: 232))
            \(command("B", "git -C App rebase", "", from: 240, to: 242))
            \(command("C", "git -C App rebase", "", from: 240, to: 242))
            \(command("B", "git rebase", "", from: 250, to: 252))
            \(command("C", "git rebase", "", from: 250, to: 252))
            -- A question stays open until the user answers it.
            INSERT INTO orchestration_v2_projection_turn_items VALUES (
                NULL, 'B', 'dynamic_tool', 'running', '\(time(390))',
                json_object('startedAt', '\(time(390))', 'input', json_object('question', 'Should I commit?'))
            );
            \(command("B", "git commit -m six", "[main 6666666] six", from: 801.05, to: 802))
            \(command("Helper of Helper", "git commit -m five", "[main 5555555] five", from: 649, to: 651))
            """
        _ = try await ProcessRunner.run(
            ["/usr/bin/sqlite3", file.path(percentEncoded: false), sql],
            in: parent.url,
            environment: [:],
            timeLimit: .seconds(10),
        )

        func commit(
            _ id: String,
            in repository: String = "/Coding/App",
            authored: TimeInterval,
            committed: TimeInterval,
        )
            -> Commit
        {
            .init(
                id: id,
                repository: URL(filePath: repository, directoryHint: .isDirectory),
                author: "Test",
                authorDate: start + authored,
                date: start + committed,
                subject: id,
            )
        }
        let findings: [Commit: T3Database.Finding] = try await T3Database(file: file).makers(of: [
            commit("1111111aaa", authored: 10, committed: 10),
            commit("2222222aaa", authored: 101, committed: 101),
            // It is on two branches of a library.
            commit("2222222aaa", authored: 101, committed: 101),
            // The user rebased it later in a terminal.
            commit("3333333aaa", authored: 101, committed: 300),
            commit("4444444aaa", authored: 400, committed: 400),
            commit("5555555aaa", authored: 650, committed: 650),
            // T3 Code recorded the command a little late.
            commit("6666666aaa", authored: 800, committed: 800),
            commit("own thread", authored: 211, committed: 211),
            // Two clones can have the same commit, and only one of them is what a command names.
            commit("own thread or named", in: "/Coding/Other", authored: 221, committed: 221),
            commit("own thread or named", authored: 221, committed: 221),
            commit("own thread and named", authored: 231, committed: 231),
            commit("either", authored: 241, committed: 241),
            commit("elsewhere", authored: 251, committed: 251),
        ])
        func makers(in repository: String) -> [Commit.ID: Set<T3Thread.ID>] {
            .init(
                uniqueKeysWithValues: findings
                    .filter { $0.key.repository == URL(filePath: repository, directoryHint: .isDirectory) }
                    .map { ($0.key.id, $0.value.makers) },
            )
        }
        #expect(makers(in: "/Coding/Other") == ["own thread or named": ["B"]])
        #expect(makers(in: "/Coding/App") == [
            "1111111aaa": ["A"],
            "2222222aaa": ["B"],
            "3333333aaa": ["B"],
            "4444444aaa": [],
            // The user does not know the threads agents start for a part of their work.
            "5555555aaa": ["A"],
            "6666666aaa": ["B"],
            "own thread": ["A"],
            "own thread or named": ["A", "B"],
            "own thread and named": ["A"],
            "either": ["B", "C"],
            "elsewhere": [],
        ])
        #expect(Set(findings.filter(\.value.isCertain).map(\.key.id)) == ["1111111aaa", "5555555aaa", "6666666aaa"])
    }

    @Test
    func `knows which threads are archived or deleted`() async throws {
        let parent: TestDirectory = try .init()
        let file: URL = parent.url.appending(path: "state.sqlite")
        let sql: String = """
            CREATE TABLE projection_projects (project_id, title, workspace_root, deleted_at);
            CREATE TABLE orchestration_v2_projection_threads (thread_id, project_id, archived_at, deleted_at);
            INSERT INTO projection_projects VALUES
                ('app', 'App', '/Code/App', NULL), ('removed', 'Removed', '/Code/Removed', '2026');
            INSERT INTO orchestration_v2_projection_threads VALUES
                ('Open', 'app', NULL, NULL), ('Archived', 'app', '2026', NULL), ('Deleted', 'app', NULL, '2026'),
                ('Of a removed project', 'removed', NULL, NULL);
            """
        _ = try await ProcessRunner.run(
            ["/usr/bin/sqlite3", file.path(percentEncoded: false), sql],
            in: parent.url,
            environment: [:],
            timeLimit: .seconds(10),
        )
        let projects: [T3Thread.ID: T3Project] = try await T3Database(file: file)
            .projects(ofOpen: ["Open", "Archived", "Deleted", "Of a removed project", "Unknown"])
        #expect(projects == [
            "Open": T3Project(
                id: "app",
                name: "App",
                directory: URL(filePath: "/Code/App", directoryHint: .isDirectory),
            ),
        ])
    }

    @Test
    func `asks again when T3 Code leaves out a thread that just changed`() async throws {
        let old: T3Thread = .init(testing: "Listed twice", .completed, isSettled: false)
        let new: T3Thread = .init(testing: "Listed twice", .running, isSettled: false)
        let changed: T3Thread = .init(testing: "Left out", .running, isSettled: false)
        let calls: Mutex<Int> = .init(0)
        let threads: [T3Thread.ID: T3Thread] = try await T3Code.threads(
            [old.id, changed.id, "Archived"],
            projects: { ids in
                .init(uniqueKeysWithValues: ids.filter { $0 != "Archived" }.map { ($0, old.project) })
            },
            list: { _ in
                calls.withLock { $0 += 1 }
                return calls.withLock(\.self) == 1 ? [old, new] : [changed]
            },
        )
        #expect(threads == [new.id: new, changed.id: changed])

        // Its work could be unfinished, so the app must not treat it like an archived one.
        await #expect(throws: T3Code.Failure.self) {
            try await T3Code.threads(["Left out"], projects: { _ in ["Left out": old.project] }, list: { _ in [] })
        }
    }

    @Test
    func `says when the database cannot be read`() async throws {
        let parent: TestDirectory = try .init()
        let commit: Commit = .init(
            id: "1111111",
            repository: URL(filePath: "/App"),
            author: "Test",
            authorDate: .now,
            date: .now,
            subject: "one",
        )
        await #expect(throws: T3Database.Failure.self) {
            try await T3Database(file: parent.url.appending(path: "missing.sqlite")).makers(of: [commit])
        }
    }

    @Test
    func `notices that T3 Code is closed`() async throws {
        let parent: TestDirectory = try .init()
        let file: URL = parent.url.appending(path: "state.sqlite")
        var database: OpaquePointer? = nil
        #expect(sqlite3_open(file.path(percentEncoded: false), &database) == SQLITE_OK)
        #expect(sqlite3_exec(database, "PRAGMA journal_mode = WAL; CREATE TABLE a (b)", nil, nil, nil) == SQLITE_OK)
        #expect(sqlite3_close(database) == SQLITE_OK)
        // Apple's SQLite keeps these files, the one in T3 Code does not.
        for suffix in ["-shm", "-wal"] {
            try? FileManager.default.removeItem(at: parent.url.appending(path: "state.sqlite\(suffix)"))
        }
        let commit: Commit = .init(
            id: "1111111",
            repository: URL(filePath: "/App"),
            author: "Test",
            authorDate: .now,
            date: .now,
            subject: "one",
        )
        await #expect(throws: T3Code.NotRunning.self) {
            try await T3Database(file: file).makers(of: [commit])
        }
    }
}
