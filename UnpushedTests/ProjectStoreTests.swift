//
//  ProjectStoreTests.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation
import Testing

@Suite(.timeLimit(.minutes(1)))
struct ProjectStoreTests {
    // MARK: - Pushing

    @Test
    func `keeps the commits in the list when a push is stopped`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("waiting")
        let started: URL = test.parent.url.appending(path: "started")
        try test.writeHook("pre-push", in: test.directory.appending(path: ".git"), """
            touch '\(started.path(percentEncoded: false))'
            sleep 60
            """)
        let store: ProjectStore = await self.startedStore(test.parent)

        store.push(store.waiting[0])
        try await self.wait { FileManager.default.fileExists(atPath: started.path(percentEncoded: false)) }
        store.stop(store.projects[0])
        try await self.wait { store.projects[0].activity == .idle }

        #expect(store.projects[0].problem == nil)
        #expect(store.waiting.map { $0.commits.map(\.subject) } == [["waiting"]])
    }

    @Test
    func `shows why a push failed`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("waiting")
        try test.writeHook("pre-push", in: test.directory.appending(path: ".git"), "echo 'tests failed'; exit 1")
        let store: ProjectStore = await self.startedStore(test.parent)

        store.push(store.waiting[0])
        try await self.wait { store.projects[0].activity == .idle }

        #expect(store.projects[0].problem?.details.contains("tests failed") == true)
        #expect(store.waiting.count == 1)

        store.dismissProblem(of: store.projects[0])
        #expect(store.projects[0].problem == nil)
        store.push(store.waiting[0])
        try await self.wait { store.projects[0].activity == .idle }
        #expect(store.projects[0].problem != nil)

        // Pushing from a terminal instead settles the problem.
        try await test.run("push", "--no-verify", "origin", "main")
        await store.refreshEverything()
        #expect(store.projects[0].problem == nil)
        #expect(store.waiting.isEmpty)
    }

    @Test
    func `says why it could not find out what a stopped push did`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("waiting")
        let started: URL = test.parent.url.appending(path: "started")
        try test.writeHook("pre-push", in: test.directory.appending(path: ".git"), """
            touch '\(started.path(percentEncoded: false))'
            sleep 60
            """)
        let store: ProjectStore = await self.startedStore(test.parent)

        store.push(store.waiting[0])
        try await self.wait { FileManager.default.fileExists(atPath: started.path(percentEncoded: false)) }
        try FileManager.default.removeItem(at: test.gitHub)
        store.stop(store.projects[0])
        try await self.wait { store.projects[0].activity == .idle }

        #expect(store.projects[0].problem?.title == "Could not check whether PlantCare reached main on GitHub")
        #expect(store.pushRuns
            .values
            .first?
            .log
            .contains { $0.contains("does not appear to be a git repository") } == true)
    }

    @Test
    func `shows the output of lefthook's checks while they run`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        let proceed: URL = test.parent.url.appending(path: "proceed")
        // YAML indents with two spaces.
        // swiftlint:disable indentation_width
        try await test.installLefthook(
            """
            pre-push:
              commands:
                tests:
                  run: echo compiling && until [ -e '\(proceed.path(percentEncoded: false))' ]; do sleep 0.1; done
                zebra:
                  run: echo "pushing $(cut -d ' ' -f 1)"
                  use_stdin: true

            """,
            // swiftlint:enable indentation_width
        )
        try await test.commit("waiting")
        let store: ProjectStore = await self.startedStore(test.parent)

        store.push(store.waiting[0])
        let run: PushRun = try #require(store.pushRuns.values.first)
        #expect(store.selection == .push(run))
        try await self.wait { run.latestLine == "compiling" }
        #expect(run.checks.map(\.name) == ["tests", "zebra"])
        #expect(run.checks[1].state == .waiting)

        try Data().write(to: proceed)
        try await self.wait { store.projects[0].activity == .idle }
        #expect(run.checks.map(\.state) == [.passed, .passed])
        #expect(run.upload == .passed)
        #expect(run.log.contains { $0.hasPrefix("  pushing ") && $0.count > 20 })
        #expect(try await test.subjectOnGitHub(of: "main") == "waiting")
    }

    // MARK: - Pulling

    @Test
    func `pulls a project that has nothing waiting`() async throws {
        let parent: TestDirectory = try .init()
        for name in ["Zebra", "Alarm"] {
            let test: TestRepository = try await .init(name: name, in: parent)
            try await test.commit("first")
            try await test.commitOnGitHub("theirs", changing: "theirs.txt")
        }
        let store: ProjectStore = await self.startedStore(parent)
        #expect(store.behind.map(\.project.name) == ["Alarm", "Zebra"])
        #expect(store.behind.map { $0.snapshot.incoming.map(\.subject) } == [["theirs"], ["theirs"]])
        #expect(store.waiting.isEmpty)

        let project: Project = store.behind[0].project
        store.pull(project)
        #expect(store.projects.first { $0.id == project.id }?.activity == .pulling)
        try await self.wait { store.projects.allSatisfy { $0.activity == .idle } }

        #expect(store.behind.map(\.project.name) == ["Zebra"])
        #expect(store.projects.allSatisfy { $0.problem == nil })
    }

    @Test
    func `shows why a pull failed until someone else pulls`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        try await test.commitOnGitHub("theirs", changing: "file.txt")
        try await test.commit("mine")
        let store: ProjectStore = await self.startedStore(test.parent)
        #expect(store.behind.isEmpty)
        #expect(store.waiting.map { $0.snapshot.incoming.map(\.subject) } == [["theirs"]])

        store.pull(store.waiting[0].project)
        try await self.wait { store.projects[0].activity == .idle }
        #expect(store.projects[0].problem?.title == "Could not pull PlantCare")
        #expect(store.projects[0].problem?.details.contains("file.txt") == true)
        #expect(store.waiting.map { $0.commits.map(\.subject) } == [["mine"]])

        try await test.run("rebase", "--strategy-option", "theirs", "origin/main")
        await store.refreshEverything()
        #expect(store.projects[0].problem == nil)
        #expect(store.waiting[0].snapshot.pushState == .ready(.init(name: "main", isUpstreamSet: false)))
    }

    @Test
    func `shows a pull that could not be undone until someone ends it`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        try await test.commitOnGitHub("theirs", changing: "file.txt")
        try await test.commit("mine")
        let locked: Git = try test.repository(running: "touch .git/index.lock", before: "'reset '*").git
        let store: ProjectStore = .init(testing: test.parent.url) { locked.environment } threads: { _ in [:] }
        await store.start()

        store.pull(store.waiting[0].project)
        try await self.wait { store.projects[0].activity == .idle }

        #expect(store.waiting.isEmpty)
        #expect(store.behind.isEmpty)
        #expect(store.unlistedActions.map(\.name) == ["PlantCare"])
        #expect(store.projects[0].problem?.details.contains("git rebase --abort") == true)

        try FileManager.default.removeItem(at: test.directory.appending(path: ".git/index.lock"))
        try await test.run("rebase", "--abort")
        await store.refreshEverything()
        #expect(store.projects[0].problem == nil)
        #expect(store.waiting.map { $0.snapshot.incoming.map(\.subject) } == [["theirs"]])
    }

    @Test
    func `does not take what it read before a pull for the end of an unfinished one`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        try await test.commitOnGitHub("theirs", changing: "file.txt")
        try await test.commit("mine")
        let locked: Git = try test.repository(running: "touch .git/index.lock", before: "'reset '*").git
        var isHeld: Bool = false
        var isWaiting: Bool = false
        let store: ProjectStore = .init(testing: test.parent.url) { locked.environment } threads: { _ in
            while isHeld {
                isWaiting = true
                try await Task.sleep(for: .milliseconds(20))
            }
            return [:]
        }
        await store.start()

        // Reads the project before the pull and gets its threads after it.
        isHeld = true
        let refresh: Task<Void, Never> = .init { await store.refreshAfterActivation() }
        try await self.wait { isWaiting }
        store.pull(store.waiting[0].project)
        try await self.wait { store.projects[0].activity == .finishing }
        isHeld = false
        await refresh.value
        try await self.wait { store.projects[0].activity == .idle }

        #expect(store.projects[0].problem?.details.contains("git rebase --abort") == true)
    }

    @Test
    func `lists a project an agent works in as behind`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        try await test.commitOnGitHub("theirs", changing: "theirs.txt")
        try await test.commit("unfinished")
        let store: ProjectStore = .init(testing: test.parent.url) { TestRepository.environment } threads: { commits in
            let thread: T3Thread = .init(testing: "Thread", .running, isSettled: false)
            return .init(uniqueKeysWithValues: commits.map { ($0, [thread]) })
        }
        await store.start()

        #expect(store.waiting.isEmpty)
        #expect(store.behind.map(\.project.name) == ["PlantCare"])
        #expect(store.behind[0].project.workInProgress != nil)
    }

    // MARK: - Releasing

    @Test
    func `releases as soon as the confirmation is on screen`() async throws {
        let test: TestRepository = try await self.repositoryWithRelease(name: "PlantCare", in: TestDirectory())
        let store: ProjectStore = await self.startedStore(test.parent)

        store.prepareRelease(of: store.projects[0])
        try await self.wait { store.releaseCandidate != nil }
        let candidate: ReleaseCandidate = try #require(store.releaseCandidate)
        #expect(candidate.environments.unreleased.map(\.subject) == ["unreleased"])
        store.release(candidate)
        try await self.wait { store.projects[0].activity == .idle }

        #expect(store.projects[0].problem == nil)
        #expect(try await test.subjectOnGitHub(of: "prod") == "unreleased")
        #expect(store.withEnvironments.map(\.environments.state) == [.upToDate])
    }

    /// AppPlatform plans the production configuration only when a push goes to prod.
    @Test(arguments: [true, false])
    func `runs every check except the tests before a release`(isConfigurationValid: Bool) async throws {
        let test: TestRepository = try await self.repositoryWithRelease(name: "PlantCare", in: TestDirectory())
        // As if the commit had landed on GitHub and nobody pulled it. Lefthook then sees no difference to prod.
        try await test.run("reset", "--hard", "origin/prod")
        // YAML indents with two spaces.
        // swiftlint:disable indentation_width
        try await test.installLefthook(
            """
            pre-push:
              commands:
                railway-config:
                  run: echo "planning $(cut -d ' ' -f 3)"; \(isConfigurationValid)
                  use_stdin: true
                tests:
                  run: "false"

            """,
            // swiftlint:enable indentation_width
        )
        let store: ProjectStore = await self.startedStore(test.parent)

        store.prepareRelease(of: store.projects[0])
        try await self.wait { store.releaseCandidate != nil }
        try store.release(#require(store.releaseCandidate))
        try await self.wait { store.projects[0].activity == .idle }

        let run: PushRun = try #require(store.pushRuns.values.first)
        #expect(run.log.contains("  planning refs/heads/prod"))
        #expect(run.checks.map(\.name) == ["railway-config", "tests"])
        #expect(run.checks.map(\.state) == [isConfigurationValid ? .passed : .failed, .skipped])
        #expect(try await test.subjectOnGitHub(of: "prod") == (isConfigurationValid ? "unreleased" : "first"))
    }

    @Test
    func `says that a release was refused even when prod has its commits already`() async throws {
        let test: TestRepository = try await self.repositoryWithRelease(name: "PlantCare", in: TestDirectory())
        let store: ProjectStore = await self.startedStore(test.parent)
        store.prepareRelease(of: store.projects[0])
        try await self.wait { store.releaseCandidate != nil }

        // Someone releases the same commits from a terminal while the confirmation is open.
        try await test.run("push", "origin", "staging:prod")
        try store.release(#require(store.releaseCandidate))
        try await self.wait { store.projects[0].activity == .idle }

        #expect(store.projects[0].problem?.title == "Could not release PlantCare")
        #expect(store.pushRuns.values.first?.isFailed == true)
    }

    @Test
    func `does not wonder about prod when a release could not start`() async throws {
        let test: TestRepository = try await self.repositoryWithRelease(name: "PlantCare", in: TestDirectory())
        let store: ProjectStore = await self.startedStore(test.parent)
        store.prepareRelease(of: store.projects[0])
        try await self.wait { store.releaseCandidate != nil }

        try FileManager.default.removeItem(at: test.gitHub)
        try store.release(#require(store.releaseCandidate))
        try await self.wait { store.projects[0].activity == .idle }

        #expect(store.projects[0].problem?.title == "Could not release PlantCare")
    }

    @Test
    func `asks about one release at a time`() async throws {
        let parent: TestDirectory = try .init()
        _ = try await self.repositoryWithRelease(name: "PlantCare", in: parent)
        _ = try await self.repositoryWithRelease(name: "Alarm", in: parent)
        let store: ProjectStore = await self.startedStore(parent)
        let first: Project = try #require(store.projects.first { $0.name == "PlantCare" })
        let second: Project = try #require(store.projects.first { $0.name == "Alarm" })

        store.prepareRelease(of: first)
        store.prepareRelease(of: second)
        try await self.wait { store.releaseCandidate != nil }
        store.prepareRelease(of: second)

        #expect(store.projects.allSatisfy { $0.activity == .idle })
        #expect(store.releaseCandidate?.projectName == "PlantCare")
    }

    @Test
    func `says when a release reached prod before it was stopped`() async throws {
        let test: TestRepository = try await self.repositoryWithRelease(name: "PlantCare", in: TestDirectory())
        let store: ProjectStore = await self.startedStore(test.parent)
        store.prepareRelease(of: store.projects[0])
        try await self.wait { store.releaseCandidate != nil }

        // "GitHub" has already moved prod when it runs this.
        let received: URL = test.parent.url.appending(path: "received")
        try test.writeHook("post-receive", in: test.gitHub, """
            touch '\(received.path(percentEncoded: false))'
            sleep 60
            """)
        try store.release(#require(store.releaseCandidate))
        try await self.wait { FileManager.default.fileExists(atPath: received.path(percentEncoded: false)) }
        store.stop(store.projects[0])
        try await self.wait { store.projects[0].activity == .idle }

        #expect(store.projects[0].problem?.title == "PlantCare was released before it could be stopped")
        #expect(store.withEnvironments.map(\.environments.state) == [.upToDate])
    }

    private func repositoryWithRelease(name: String, in parent: TestDirectory) async throws -> TestRepository {
        let test: TestRepository = try await .init(name: name, in: parent)
        try await test.addEnvironments()
        try await test.commit("unreleased")
        try await test.run("push", "origin", "staging")
        return test
    }

    // MARK: - Refreshing

    @Test
    func `keeps a failed check visible when Refresh interrupts a running one`() async throws {
        let parent: TestDirectory = try .init()
        let missing: TestRepository = try await .init(name: "Alarm", in: parent)
        let slow: TestRepository = try await .init(name: "PlantCare", in: parent)
        try FileManager.default.removeItem(at: missing.gitHub)
        try await slow.run("config", "remote.origin.uploadpack", "sleep 1; git-upload-pack")
        let store: ProjectStore = await self.startedStore(parent)
        #expect(self.failedChecks(in: store) == ["Could not check Alarm on GitHub"])

        async let running: Void = store.fetchForTesting()
        async let refresh: Void = store.refreshEverything()
        _ = await (running, refresh)

        #expect(self.failedChecks(in: store) == ["Could not check Alarm on GitHub"])
    }

    @Test
    func `drops a clone that moved to another owner on Refresh`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("waiting")
        let store: ProjectStore = await self.startedStore(test.parent)
        #expect(store.waiting.count == 1)

        try await test.run("remote", "set-url", "origin", "https://example.com/PlantCare.git")
        await store.refreshEverything()

        #expect(store.projects.isEmpty)
    }

    @Test
    func `Refresh starts again after a failed start`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        var isShellReadable: Bool = false
        let store: ProjectStore = .init(testing: test.parent.url) {
            guard isShellReadable else {
                throw LoginShell.Unreadable(shell: "fish", output: "")
            }

            return TestRepository.environment
        } threads: { _ in [:] }
        await store.start()
        #expect(store.projects.isEmpty)

        isShellReadable = true
        await store.refreshEverything()
        #expect(store.projects.map(\.name) == ["PlantCare"])
    }

    @Test
    func `shows a commit made while other projects were still loading`() async throws {
        let parent: TestDirectory = try .init()
        let changed: TestRepository = try await .init(name: "PlantCare", in: parent)
        try await changed.commit("first")
        let slow: TestRepository = try await .init(name: "Slow", in: parent)
        try await slow.commit("first")
        // Reading the slow project takes long enough for an agent to commit in the other one, which was read already.
        let tools: URL = parent.url.appending(path: "tools", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: false)
        let git: URL = tools.appending(path: "git")
        let path: String = try #require(TestRepository.environment["PATH"])
        try Data(
            """
            #!/bin/sh
            PATH=\(path)
            case "$PWD $*" in
                */Slow\\ status*) sleep 1; git -C ../PlantCare commit --allow-empty --message meanwhile >&2 ;;
            esac
            exec git "$@"
            """.utf8,
        ).write(to: git)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: git.path(percentEncoded: false),
        )

        let store: ProjectStore = .init(testing: parent.url) {
            TestRepository.environment.merging(["PATH": "\(tools.path(percentEncoded: false)):\(path)"]) { $1 }
        } threads: { _ in [:] }
        await store.start()
        try await self.wait {
            store.waiting.contains { $0.commits[0].subject == "meanwhile" }
        }
    }

    // MARK: - Disabling

    @Test
    func `leaves out a disabled project until it is enabled again`() async throws {
        let parent: TestDirectory = try .init()
        for name in ["Alarm", "PlantCare"] {
            let test: TestRepository = try await .init(name: name, in: parent)
            try await test.commit("waiting")
        }
        let store: ProjectStore = await self.startedStore(parent)
        let id: Project.ID = try #require(store.projects.first { $0.name == "Alarm" }?.id)
        try FileManager.default.removeItem(at: parent.url.appending(path: "github.com/RiviaCorp/Alarm.git"))
        await store.refreshEverything()
        #expect(self.failedChecks(in: store) == ["Could not check Alarm on GitHub"])

        store.setEnabled(false, id)
        // The settings outlive the test.
        defer { store.setEnabled(true, id) }
        try await self.wait { store.projects.map(\.name) == ["PlantCare"] && self.isFetched(store) }
        #expect(store.waiting.map(\.project.name) == ["PlantCare"])

        let restarted: ProjectStore = await self.startedStore(parent)
        #expect(restarted.projects.map(\.name) == ["PlantCare"])
        #expect(restarted.disabled.contains(id))

        store.setEnabled(true, id)
        try await self.wait { store.waiting.count == 2 }
        try await self.wait { self.failedChecks(in: store) == ["Could not check Alarm on GitHub"] }
    }

    @Test
    func `enables several projects right after each other`() async throws {
        let parent: TestDirectory = try .init()
        let names: [String] = ["Alarm", "PlantCare", "Roomday"]
        for name in names {
            let test: TestRepository = try await .init(name: name, in: parent)
            try await test.commit("waiting")
        }
        let store: ProjectStore = await self.startedStore(parent)
        let ids: [Project.ID] = store.projects.map(\.id)
        for id in ids {
            store.setEnabled(false, id)
        }
        defer { ids.forEach { store.setEnabled(true, $0) } }
        try await self.wait { store.projects.isEmpty && self.isFetched(store) }

        for id in ids {
            store.setEnabled(true, id)
        }
        try await self.wait { store.waiting.count == 3 }
        try await self.wait { self.isFetched(store) }
        #expect(Set(store.projects.map(\.name)) == Set(names))
    }

    // MARK: - Threads

    @Test
    func `pushes finished work without the unfinished work on top of it`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        for subject in ["first", "second", "third"] {
            try await test.commit(subject)
        }
        var isSecondSettled: Bool = false
        let store: ProjectStore = .init(testing: test.parent.url) { TestRepository.environment } threads: { commits in
            .init(uniqueKeysWithValues: commits.map { commit in
                let isSecond: Bool = commit.subject == "second"
                let thread: T3Thread = .init(
                    testing: "By \(commit.subject)",
                    isSecond ? .failed : .completed,
                    isSettled: isSecond && isSecondSettled,
                )
                return (commit, [thread])
            })
        }
        func titles(_ work: [UnpushedWork]) -> [[String]] {
            work.flatMap(\.parts).map { $0.threads.map(\.title) + $0.commits.map(\.subject) }
        }
        await store.start()
        #expect(titles(store.waiting) == [["By first", "first"]])
        #expect(titles(store.inProgress) == [["By third", "third"], ["By second", "second"]])
        #expect(store.projects[0].unpushedThreads.map(\.title) == ["By third", "By second", "By first"])

        store.push(store.waiting[0])
        #expect(store.pushRuns.values.first?.threads.map(\.title) == ["By first"])
        try await self.wait { store.projects[0].activity == .idle }
        #expect(try await test.subjectOnGitHub(of: "main") == "first")
        #expect(store.waiting.isEmpty)
        #expect(titles(store.inProgress) == [["By third", "third"], ["By second", "second"]])

        isSecondSettled = true
        await store.refreshAfterActivation()
        #expect(titles(store.waiting) == [["By third", "third"], ["By second", "second"]])
        #expect(store.inProgress.isEmpty)
    }

    @Test
    func `pushes unfinished work whose agents do not work right now`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        for subject in ["finished", "waiting", "on top", "running"] {
            try await test.commit(subject)
        }
        var status: T3Thread.Status = .running
        let store: ProjectStore = .init(testing: test.parent.url) { TestRepository.environment } threads: { commits in
            .init(uniqueKeysWithValues: commits.map { commit in
                let thread: T3Thread = switch commit.subject {
                    case "finished":
                        .init(testing: "Finished", .completed, isSettled: false)

                    case "running":
                        .init(testing: "Running", .running, isSettled: false)

                    default:
                        .init(testing: "Waiting", status, isSettled: false)
                }
                return (commit, [thread])
            })
        }
        await store.start()
        #expect(store.waiting.map { $0.commits.map(\.subject) } == [["finished"]])
        let commits: [Commit] = try #require(store.projects[0].snapshot).waiting
        #expect(commits.map { store.projects[0].pushableWork(from: $0)?.commits.count } == [nil, nil, nil, 1])

        status = .waiting
        await store.refreshAfterActivation()
        #expect(commits.map { store.projects[0].pushableWork(from: $0)?.commits.count } == [nil, 3, 2, 1])
        // A fix for a failed push of the two oldest ones counts, although a running agent committed on top of it.
        #expect(store.projects[0].newestPushableCommit(besides: Array(commits[2...])) == commits[1])
        #expect(store.projects[0].newestPushableCommit(besides: Array(commits[1...])) == nil)
        #expect(store.waiting.map { $0.commits.map(\.subject) } == [["finished"]])

        try store.push(#require(store.projects[0].pushableWork(from: commits[1])))
        try await self.wait { store.projects[0].activity == .idle }
        #expect(try await test.subjectOnGitHub(of: "main") == "on top")
        #expect(store.projects[0].snapshot?.waiting.map(\.subject) == ["running"])
    }

    @Test
    func `offers each thread once`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        for subject in ["first", "second", "third"] {
            try await test.commit(subject)
        }
        let store: ProjectStore = .init(testing: test.parent.url) { TestRepository.environment } threads: { commits in
            .init(uniqueKeysWithValues: commits.map { commit in
                let title: String = commit.subject == "second" ? "Between" : "Around"
                return (commit, [.init(testing: title, .completed, isSettled: false)])
            })
        }
        await store.start()

        #expect(store.waiting[0].parts.map { $0.threads.map(\.title) } == [["Around"], ["Between"], ["Around"]])
        #expect(store.waiting[0].threads.map(\.title) == ["Around", "Between"])
    }

    @Test
    func `finds the threads of branches until the list is closed`() async throws {
        let parent: TestDirectory = try .init()
        let commits: [Commit] = ["second", "first", "by hand"].map { subject in
            .init(
                id: subject,
                repository: URL(filePath: "/App"),
                author: "Test",
                authorDate: .now,
                date: .now,
                subject: subject,
            )
        }
        let thread: T3Thread = .init(testing: "Alarm", .running, isSettled: false)
        var failure: any Error? = nil
        let store: ProjectStore = .init(testing: parent.url) { TestRepository.environment } threads: { _ in
            if let failure {
                throw failure
            }
            return [commits[0]: [thread], commits[1]: [thread]]
        }

        func read() async -> Project.Threads {
            var threads: Project.Threads = .reading
            let list: Task<Void, Never> = .init {
                await store.keepReadingThreads(ofBranchesWith: commits) { threads = $0 }
            }
            try? await self.wait {
                if case .reading = threads {
                    false
                } else {
                    true
                }
            }
            list.cancel()
            // Ends only because the list was closed.
            await list.value
            return threads
        }
        let known: Project.Threads = await read()
        #expect(known.makers(of: commits) == [thread])
        #expect(known.makers(of: [commits[2]]).isEmpty)
        #expect(known.problem == nil)

        failure = T3Code.Failure(output: "Could not reach the T3 Code server")
        let unknown: Project.Threads = await read()
        #expect(unknown.makers(of: commits).isEmpty)
        #expect(unknown.problem?.title == "Could not read T3 threads")

        // The list was closed and opened again since the threads were read.
        failure = T3Code.NotRunning()
        let closed: Project.Threads = await read()
        #expect(closed.makers(of: commits) == [thread])
        #expect(closed.problem?.title == "T3 Code is closed")
    }

    @Test
    func `keeps the way back to a push whose thread continued`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("waiting")
        let started: URL = test.parent.url.appending(path: "started")
        let finish: URL = test.parent.url.appending(path: "finish")
        try test.writeHook("pre-push", in: test.directory.appending(path: ".git"), """
            touch '\(started.path(percentEncoded: false))'
            while [ ! -e '\(finish.path(percentEncoded: false))' ]; do sleep 0.05; done
            exit 1
            """)
        var status: T3Thread.Status = .completed
        let store: ProjectStore = .init(testing: test.parent.url) { TestRepository.environment } threads: { commits in
            let thread: T3Thread = .init(testing: "Thread", status, isSettled: false)
            return .init(uniqueKeysWithValues: commits.map { ($0, [thread]) })
        }
        await store.start()
        #expect(store.unlistedActions.isEmpty)

        store.push(store.waiting[0])
        try await self.wait { FileManager.default.fileExists(atPath: started.path(percentEncoded: false)) }
        #expect(store.unlistedActions.isEmpty)
        status = .running
        await store.refreshAfterActivation()
        #expect(store.waiting.isEmpty)
        #expect(store.unlistedActions.map(\.name) == ["PlantCare"])

        #expect(FileManager.default.createFile(atPath: finish.path(percentEncoded: false), contents: nil))
        try await self.wait { store.projects[0].activity == .idle }
        #expect(store.unlistedActions.map(\.name) == ["PlantCare"])

        store.dismissProblem(of: store.projects[0])
        #expect(store.unlistedActions.isEmpty)
    }

    @Test
    func `opens before the threads are known`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("waiting")
        let (answers, answer): (AsyncStream<Void>, AsyncStream<Void>.Continuation) = AsyncStream.makeStream()
        let store: ProjectStore = .init(testing: test.parent.url) { TestRepository.environment } threads: { _ in
            for await _ in answers {
                break
            }
            return [:]
        }
        let start: Task<Void, Never> = .init { await store.start() }
        try await self.wait { store.isReadingThreads }
        // It could belong to an agent that is still working.
        #expect(store.waiting.isEmpty)
        #expect(store.inProgress.isEmpty)

        answer.yield()
        answer.finish()
        await start.value
        #expect(!store.isReadingThreads)
        #expect(store.waiting.map { $0.commits.map(\.subject) } == [["waiting"]])
    }

    @Test
    func `lists everything when T3 Code does not answer`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("waiting")
        let store: ProjectStore = .init(testing: test.parent.url) { TestRepository.environment } threads: { _ in
            throw T3Code.Failure(output: "Could not reach the T3 Code server")
        }
        await store.start()
        #expect(store.waiting.map { $0.commits.map(\.subject) } == [["waiting"]])
        #expect(store.threadsProblem?.details == "Could not reach the T3 Code server")
    }

    @Test
    func `keeps what threads did last while T3 Code is closed`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        var status: T3Thread.Status = .running
        var failure: any Error? = nil
        let store: ProjectStore = .init(testing: test.parent.url) { TestRepository.environment } threads: { commits in
            if let failure {
                throw failure
            }
            let thread: T3Thread = .init(testing: "Thread", status, isSettled: false)
            return .init(uniqueKeysWithValues: commits.map { ($0, [thread]) })
        }
        await store.start()
        #expect(store.threadsProblem == nil)

        failure = T3Code.NotRunning()
        // Twice, because the second time there is no successful reading right before it.
        for _ in 1 ... 2 {
            await store.refreshAfterActivation()
            #expect(store.waiting.isEmpty)
            #expect(store.inProgress.map { $0.threads.map(\.title) } == [["Thread"]])
            #expect(store.threadsProblem?.title == "T3 Code is closed, so thread statuses can be out of date")
        }

        // The thread can have finished since, and its work must not stay out of reach.
        failure = T3Code.Failure(output: "T3 Code does not list a thread that is not archived.")
        await store.refreshAfterActivation()
        #expect(store.inProgress.isEmpty)
        #expect(store.waiting.map { $0.commits.map(\.subject) } == [["first"]])
        #expect(store.threadsProblem?.title == "Could not read T3 threads, so unfinished work is listed too")

        // T3 Code can fail in another way while it quits.
        failure = T3Code.NotRunning()
        await store.refreshAfterActivation()
        #expect(store.waiting.isEmpty)
        #expect(store.inProgress.map { $0.threads.map(\.title) } == [["Thread"]])

        // A branch without unpushed commits has no threads.
        try await test.run("switch", "--quiet", "--orphan", "other")
        try await self.wait { store.inProgress.isEmpty }
        try await test.run("switch", "--quiet", "main")
        try await self.wait { store.projects[0].snapshot?.waiting.isEmpty == false }
        #expect(store.inProgress.map { $0.threads.map(\.title) } == [["Thread"]])

        failure = nil
        status = .completed
        await store.refreshAfterActivation()
        failure = T3Code.NotRunning()
        try await test.commit("second")
        await store.refreshAfterActivation()
        #expect(store.waiting.flatMap(\.parts).map { $0.threads.map(\.title) } == [[], ["Thread"]])
        #expect(store.threadsProblem?.title == "T3 Code is closed, so unfinished work is listed too")
    }

    // MARK: - Libraries

    @Test
    func `lists staging on GitHub as a user of a library branch`() async throws {
        let parent: TestDirectory = try .init()
        let library: TestRepository = try await .init(name: "CoreUtils", in: parent)
        try await library.commit("first")
        try await library.run("push", "origin", "main")
        let backend: TestRepository = try await .init(name: "PlantCareBackend", in: parent)
        try await backend.addEnvironments()
        try backend.write(
            """
            "identity" : "coreutils",
            "branch" : "shared",

            """,
            to: "Package.resolved",
        )
        try await backend.commit("deps: update coreutils")
        // As if another worktree had pushed it.
        try await backend.run("push", "origin", "staging")
        try await backend.run("reset", "--hard", "HEAD~1")
        // A second clone has the same staging on GitHub.
        try await backend.git.run(
            ["clone", backend.gitHub.path(percentEncoded: false), "backup"],
            in: parent.url,
            timeLimit: .seconds(30),
        )

        let store: ProjectStore = await self.startedStore(parent)
        #expect(store.projects.map(\.name).contains("backup"))
        #expect(store.libraryBranches.map(\.users) == [[.init(projectName: "PlantCareBackend", branchName: "staging")]])
    }

    @Test
    func `tells a merged library branch from a missing one`() async throws {
        let parent: TestDirectory = try .init()
        let library: TestRepository = try await .init(name: "CoreUtils", in: parent)
        try await library.commit("first")
        try await library.run("branch", "merged")
        try await library.run("push", "origin", "main", "merged")
        for (name, branch) in [("Alarm", "missing"), ("PlantCare", "merged")] {
            let app: TestRepository = try await .init(name: name, in: parent)
            try app.write(
                """
                "identity" : "coreutils",
                "branch" : "\(branch)",

                """,
                to: "Package.resolved",
            )
            try await app.commit("deps: update coreutils")
        }

        let store: ProjectStore = await self.startedStore(parent)
        let stages: [String: String] = .init(uniqueKeysWithValues: store.libraryBranches.map { branch in
            (branch.pin.branch, String(describing: branch.stage))
        })
        #expect(stages == ["merged": "merged", "missing": "notFound"])
    }

    @Test
    func `keeps library branches without a date in one order`() async throws {
        let parent: TestDirectory = try .init()
        let library: TestRepository = try await .init(name: "CoreUtils", in: parent)
        try await library.commit("first")
        try await library.run("push", "origin", "main")
        // Enough branches that a random order is unlikely to be the right one.
        let names: [String] = ["a", "b", "c", "d", "e"]
        for name in names {
            let app: TestRepository = try await .init(name: "App-\(name)", in: parent)
            try app.write(
                """
                "identity" : "coreutils",
                "branch" : "\(name)",

                """,
                to: "Package.resolved",
            )
            try await app.commit("deps: update coreutils")
        }

        let store: ProjectStore = await self.startedStore(parent)
        #expect(store.libraryBranches.map(\.pin.branch) == names)
    }

    // MARK: - Helpers

    private func startedStore(_ parent: TestDirectory) async -> ProjectStore {
        let store: ProjectStore = .init(testing: parent.url) { TestRepository.environment } threads: { _ in [:] }
        await store.start()
        return store
    }

    private func isFetched(_ store: ProjectStore) -> Bool {
        if case .fetched = store.fetchState {
            true
        } else {
            false
        }
    }

    private func failedChecks(in store: ProjectStore) -> [String] {
        switch store.fetchState {
            case let .failed(problems):
                problems.map(\.title)

            case .fetched, .fetching, .notFetched:
                []
        }
    }

    /// The suite's time limit ends a wait that never succeeds.
    private func wait(until condition: () -> Bool) async throws {
        while !condition() {
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}
