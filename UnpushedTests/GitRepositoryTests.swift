//
//  GitRepositoryTests.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation
import Testing

struct GitRepositoryTests {
    private typealias LocalBranch = ProjectSnapshot.LocalBranch

    // MARK: - Waiting

    @Test
    func `lists unpushed commits until they are pushed`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        try await test.run("push", "--set-upstream", "origin", "main")
        try await test.commit("second")
        try await test.commit("third")
        try test.write("edit", to: "new file.txt")

        let before: ProjectSnapshot = try await test.repository.snapshot()
        let branch: LocalBranch = .init(name: "main", isUpstreamSet: true)
        #expect(before.checkout == .branch(branch))
        #expect(before.waiting.map(\.subject) == ["third", "second"])
        #expect(before.settled.map(\.subject) == ["first"])
        #expect(before.uncommittedCount == 1)
        #expect(before.incoming.isEmpty)

        try await test.repository.push(before.waiting[0], of: branch) { _ in /* The output does not matter here. */ }
        let after: ProjectSnapshot = try await test.repository.snapshot()
        #expect(after.waiting.isEmpty)
        #expect(after.settled.map(\.subject) == ["third", "second", "first"])
    }

    @Test
    func `lists a commit above everything it is based on`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("base")
        func commit(_ subject: String, at seconds: Int) async throws {
            try await test.git.stream(
                ["commit", "--allow-empty", "--message", subject],
                in: test.directory,
                addingEnvironment: ["GIT_COMMITTER_DATE": "\(seconds) +0000"],
            ) { _ in /* The output does not matter here. */ }
        }
        try await commit("unfinished", at: 1_700_000_500)
        try await test.run("switch", "--create", "side")
        // A rebase keeps the age of commits, so this can be older than the one below it.
        try await commit("older", at: 1_700_000_100)
        try await test.run("switch", "main")
        try await commit("newer", at: 1_700_000_600)
        try await test.run("merge", "--message", "merge", "side")

        let subjects: [String] = try await test.repository.snapshot().waiting.map(\.subject)

        #expect(subjects.count == 5)
        #expect(try #require(subjects.firstIndex(of: "older")) < #require(subjects.firstIndex(of: "unfinished")))
    }

    @Test
    func `pushes only the commits that were shown`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        try await test.run("push", "--set-upstream", "origin", "main")
        try await test.commit("shown")
        let shown: ProjectSnapshot = try await test.repository.snapshot()
        try await test.commit("made by an agent meanwhile")

        try await test.repository.push(shown.waiting[0], of: LocalBranch(name: "main", isUpstreamSet: true)) { _ in
            // The output does not matter here.
        }

        #expect(try await test.repository.snapshot().waiting.map(\.subject) == ["made by an agent meanwhile"])
    }

    @Test
    func `publishes a branch that is not on GitHub`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        try await test.run("push", "--set-upstream", "origin", "main")
        try await test.run("switch", "--create", "feature")
        try await test.commit("on the feature")

        let snapshot: ProjectSnapshot = try await test.repository.snapshot()
        let branch: LocalBranch = .init(name: "feature", isUpstreamSet: false)
        #expect(snapshot.checkout == .branch(branch))
        #expect(snapshot.waiting.map(\.subject) == ["on the feature"])

        try await test.repository.push(snapshot.waiting[0], of: branch) { _ in /* The output does not matter here. */ }
        #expect(try await test.run("rev-parse", "--abbrev-ref", "feature@{upstream}") == "origin/feature")
        #expect(try await test.repository.snapshot().waiting.isEmpty)
    }

    @Test
    func `pushes a branch created from prod to a branch of its own`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.addEnvironments()
        try await test.run("switch", "--create", "hotfix", "origin/prod")
        try await test.commit("fix")

        let snapshot: ProjectSnapshot = try await test.repository.snapshot()
        let branch: LocalBranch = .init(name: "hotfix", isUpstreamSet: false)
        #expect(snapshot.pushState == .ready(branch))
        #expect(snapshot.waiting.map(\.subject) == ["fix"])

        try await test.repository.push(snapshot.waiting[0], of: branch) { _ in /* The output does not matter here. */ }
        #expect(try await test.subjectOnGitHub(of: "hotfix") == "fix")
        #expect(try await test.subjectOnGitHub(of: "prod") == "first")
        #expect(try await test.run("rev-parse", "--abbrev-ref", "hotfix@{upstream}") == "origin/hotfix")
    }

    @Test
    func `leaves prod to releases`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.addEnvironments()
        try await test.run("switch", "prod")
        try await test.commit("on prod")

        #expect(try await test.repository.snapshot().pushState == .releaseOnly)
    }

    @Test
    func `does not push a commit that was amended after it was shown`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        try await test.run("push", "--set-upstream", "origin", "main")
        try await test.commit("shown")
        let shown: ProjectSnapshot = try await test.repository.snapshot()
        try await test.run("commit", "--amend", "--message", "amended")

        await #expect(throws: GitRepository.ChangedMeanwhile.self) {
            try await test.repository.push(shown.waiting[0], of: LocalBranch(name: "main", isUpstreamSet: true)) { _ in
                // The output does not matter here.
            }
        }
        #expect(try await test.subjectOnGitHub(of: "main") == "first")
    }

    @Test
    func `reads a repository without commits`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        // Without a commit, a search for library branches must not fall back to the files.
        try test.write(#"  "identity" : "coreutils","branch" : "burn""#, to: "Package.resolved")
        try await test.run("add", "--all")

        let snapshot: ProjectSnapshot = try await test.repository.snapshot()
        #expect(snapshot.headID == nil)
        #expect(snapshot.waiting.isEmpty)
        #expect(snapshot.libraryPins.isEmpty)
        #expect(snapshot.uncommittedCount == 1)
    }

    @Test
    func `changes no file when GitHub has nothing new`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        try await test.run("push", "--set-upstream", "origin", "main")

        // Any change in `.git` outside `objects` makes the app read the project again.
        func modificationDates() throws -> [String: Date] {
            let gitDirectory: URL = test.directory.appending(path: ".git")
            let paths: [String] = try FileManager.default
                .subpathsOfDirectory(atPath: gitDirectory.path(percentEncoded: false))
                .filter { !$0.hasPrefix("objects") }
            return try .init(uniqueKeysWithValues: paths.map { path in
                let file: String = gitDirectory.appending(path: path).path(percentEncoded: false)
                return try (
                    path,
                    #require(FileManager.default.attributesOfItem(atPath: file)[.modificationDate] as? Date),
                )
            })
        }

        try await test.repository.fetch()
        let before: [String: Date] = try modificationDates()
        try await test.repository.fetch()
        #expect(try modificationDates() == before)
    }

    @Test
    func `lists commits of other branches that are only on another remote`() async throws {
        let test: TestRepository = try await .init(name: "Zip")
        try await test.commit("first")
        try await test.run("push", "--set-upstream", "origin", "main")
        try await test.run("switch", "--create", "sync")
        try await test.commit("from upstream")
        try await test.run("update-ref", "refs/remotes/upstream/main", "sync")
        try await test.run("switch", "main")

        let other: [OtherBranch] = try await test.repository.snapshot().otherBranches
        #expect(other.map { $0.commits.map(\.subject) } == [["from upstream"]])
    }

    @Test
    func `forgets branches that were deleted on GitHub`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        try await test.run("push", "--set-upstream", "origin", "main")
        try await test.run("switch", "--create", "feature")
        try await test.commit("pushed once")
        try await test.run("push", "--set-upstream", "origin", "feature")
        #expect(try await test.repository.snapshot().waiting.isEmpty)

        try await test.git.run(["branch", "--delete", "--force", "feature"], in: test.gitHub, timeLimit: .seconds(30))
        try await test.repository.fetch()

        #expect(try await test.repository.snapshot().waiting.map(\.subject) == ["pushed once"])
    }

    @Test
    func `lists commits that are only on GitHub`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        try await test.commit("second")
        try await test.run("push", "--set-upstream", "origin", "main")
        try await test.run("reset", "--hard", "HEAD~1")

        #expect(try await test.repository.snapshot().incoming.map(\.subject) == ["second"])
    }

    // MARK: - Pulling

    private let main: ProjectSnapshot.LocalBranch = .init(name: "main", isUpstreamSet: false)

    @Test
    func `puts unpushed commits on top of the ones on GitHub`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        try await test.commitOnGitHub("theirs", changing: "theirs.txt")
        try test.write("mine", to: "mine.txt")
        try await test.run("add", "--all")
        try await test.run("commit", "--message", "mine", "--date", "2026-01-02T10:00:00Z")
        let before: ProjectSnapshot = try await test.repository.snapshot()
        #expect(before.pushState == .behind(self.main))

        try await test.repository.pull(before.incoming[0], of: self.main, head: before.headID)

        let after: ProjectSnapshot = try await test.repository.snapshot()
        #expect(after.pushState == .ready(self.main))
        #expect(after.waiting.map(\.subject) == ["mine"])
        #expect(after.waiting[0].date == before.waiting[0].authorDate)
        #expect(try await test.run("log", "--format=%s") == "mine\ntheirs\nfirst")
    }

    @Test(arguments: [true, false])
    func `pulls only the commits that were shown`(hasUnpushedCommit: Bool) async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        try await test.commitOnGitHub("shown", changing: "shown.txt")
        if hasUnpushedCommit {
            try test.write("mine", to: "mine.txt")
            try await test.run("add", "--all")
            try await test.run("commit", "--message", "mine")
        }
        let before: ProjectSnapshot = try await test.repository.snapshot()
        // Someone else pushes another commit, which this clone does not know yet.
        let other: URL = test.parent.url.appending(path: "other clone")
        try await test.run(
            "clone",
            "--quiet",
            "--branch",
            "main",
            test.gitHub.path(percentEncoded: false),
            other.path(percentEncoded: false),
        )
        for command in [["commit", "--allow-empty", "--message", "later"], ["push", "origin", "main"]] {
            try await test.git.run(command, in: other, timeLimit: .seconds(30))
        }

        try await test.repository.pull(before.incoming[0], of: self.main, head: before.headID)

        let after: ProjectSnapshot = try await test.repository.snapshot()
        #expect(after.waiting.map(\.subject) == (hasUnpushedCommit ? ["mine"] : []))
        #expect(after.incoming.map(\.subject) == ["later"])
        #expect(try await test.run("log", "--format=%s").hasSuffix("shown\nfirst"))
    }

    @Test
    func `does not pull a commit that was removed from GitHub`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        try await test.run("push", "origin", "main")
        try await test.commitOnGitHub("removed", changing: "removed.txt")
        let before: ProjectSnapshot = try await test.repository.snapshot()
        try await test.git.run(["update-ref", "refs/heads/main", "main~1"], in: test.gitHub, timeLimit: .seconds(30))

        await #expect(throws: GitRepository.ChangedMeanwhile.self) {
            try await test.repository.pull(before.incoming[0], of: self.main, head: before.headID)
        }
        #expect(try await test.repository.snapshot().headID == before.headID)
    }

    @Test
    func `changes nothing when the commits conflict with the ones on GitHub`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        try await test.commitOnGitHub("theirs", changing: "file.txt")
        try await test.commit("mine")
        let before: ProjectSnapshot = try await test.repository.snapshot()

        let conflict: GitRepository.PullConflict? = await #expect(throws: GitRepository.PullConflict.self) {
            try await test.repository.pull(before.incoming[0], of: self.main, head: before.headID)
        }

        #expect(conflict?.files == ["file.txt"])
        #expect(try await test.run("status", "--porcelain").isEmpty)
        let after: ProjectSnapshot = try await test.repository.snapshot()
        #expect(after.headID == before.headID)
        #expect(after.pushState == .behind(self.main))
    }

    @Test(arguments: [true, false], [true, false])
    func `keeps uncommitted changes when pulling`(hasUnpushedCommit: Bool, isStaged: Bool) async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        try await test.commitOnGitHub("theirs", changing: "theirs.txt")
        if hasUnpushedCommit {
            try await test.commit("mine")
        }
        try test.write("edited", to: "file.txt")
        if isStaged {
            try await test.run("add", "--all")
        }
        let before: ProjectSnapshot = try await test.repository.snapshot()

        do {
            try await test.repository.pull(before.incoming[0], of: self.main, head: before.headID)
            #expect(!hasUnpushedCommit)
            #expect(try await test.repository.snapshot().incoming.isEmpty)
        } catch is GitRepository.UncommittedChanges {
            #expect(hasUnpushedCommit)
            #expect(try await test.repository.snapshot().headID == before.headID)
        }

        #expect(try await test.run("diff", "HEAD").contains("+edited"))
    }

    @Test(arguments: [true, false], [true, false])
    func `names the uncommitted files that a pull would overwrite`(
        hasUnpushedCommit: Bool,
        isTracked: Bool,
    )
        async throws
    {
        let test: TestRepository = try await .init(name: "PlantCare")
        let files: [String] = ["a file.txt", "b.txt", "č.txt"]
        if isTracked {
            for file in files {
                try test.write("first", to: file)
            }
        }
        try await test.run("add", "--all")
        try await test.run("commit", "--allow-empty", "--message", "first")
        for file in files {
            try test.write("theirs", to: file)
        }
        try await test.run("add", "--all")
        try await test.run("commit", "--message", "theirs")
        try await test.run("push", "origin", "main")
        try await test.run("reset", "--hard", "HEAD~1")
        if hasUnpushedCommit {
            try test.write("mine", to: "mine.txt")
            try await test.run("add", "--all")
            try await test.run("commit", "--message", "mine")
        }
        for file in files {
            try test.write("edited", to: file)
        }
        let before: ProjectSnapshot = try await test.repository.snapshot()

        do {
            try await test.repository.pull(before.incoming[0], of: self.main, head: before.headID)
            Issue.record("Git pulled over uncommitted changes")
        } catch let refusal as GitRepository.WouldOverwriteChanges {
            #expect(refusal.files == files)
        } catch is GitRepository.UncommittedChanges {
            // Git does not look at single files before a rebase when tracked ones changed.
            #expect(hasUnpushedCommit && isTracked)
        }

        #expect(try await test.repository.snapshot().headID == before.headID)
        for file in files {
            #expect(try String(contentsOf: test.repository.directory.appending(path: file), encoding: .utf8) ==
                "edited")
        }
    }

    @Test(arguments: [true, false])
    func `changes only the branch whatever the personal settings are`(hasUnpushedCommit: Bool) async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        for setting in ["fetch.pruneTags", "merge.autoStash", "push.followTags", "rebase.updateRefs"] {
            try await test.run("config", setting, "true")
        }
        try await test.commit("first")
        try await test.commitOnGitHub("theirs", changing: "theirs.txt")
        if hasUnpushedCommit {
            try await test.commit("mine")
        }
        try await test.run("branch", "other")
        try await test.run("tag", "--annotate", "--message", "local", "local")
        let shown: ProjectSnapshot = try await test.repository.snapshot()

        if !hasUnpushedCommit {
            try test.write("edited", to: "theirs.txt")
            try await test.run("add", "--all")
            await #expect(throws: GitRepository.WouldOverwriteChanges.self) {
                try await test.repository.pull(shown.incoming[0], of: self.main, head: shown.headID)
            }
            #expect(try await test.run("status", "--porcelain") == "A  theirs.txt")
            try await test.run("rm", "--force", "theirs.txt")
        }
        try await test.repository.pull(shown.incoming[0], of: self.main, head: shown.headID)
        #expect(try await test.run("rev-parse", "other") == shown.headID)

        try await test.commit("last")
        try await test.run("tag", "--annotate", "--message", "local", "newest")
        let commit: Commit = try #require(await test.repository.snapshot().waiting.first)
        try await test.repository.push(commit, of: self.main) { _ in /* Not needed. */ }
        #expect(try await test.run("ls-remote", "--tags", "origin").isEmpty)
        #expect(try await test.run("tag") == "local\nnewest")
    }

    @Test
    func `does not take an unpushed merge apart`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        try await test.commitOnGitHub("theirs", changing: "theirs.txt")
        try await test.run("switch", "--create", "side")
        try test.write("side", to: "side.txt")
        try await test.run("add", "--all")
        try await test.run("commit", "--message", "side")
        try await test.run("switch", "main")
        try await test.commit("mine")
        try await test.run("merge", "--message", "merge", "side")
        try test.write("last", to: "last.txt")
        try await test.run("add", "--all")
        try await test.run("commit", "--message", "last")
        let before: ProjectSnapshot = try await test.repository.snapshot()

        let refusal: GitRepository.UnpushedMerge? = await #expect(throws: GitRepository.UnpushedMerge.self) {
            try await test.repository.pull(before.incoming[0], of: self.main, head: before.headID)
        }

        #expect(refusal?.subject == "merge")
        #expect(try await test.repository.snapshot() == before)
    }

    @Test(arguments: [true, false])
    func `does not bring back a deleted file`(isStaged: Bool) async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try test.write("first", to: "gone on both sides.txt")
        try await test.commit("first")
        try await test.run("rm", "gone on both sides.txt")
        try await test.commitOnGitHub("theirs", changing: "file.txt")
        for file in ["file.txt", "gone on both sides.txt"] {
            if isStaged {
                try await test.run("rm", file)
            } else {
                try FileManager.default.removeItem(at: test.directory.appending(path: file))
            }
        }
        let before: ProjectSnapshot = try await test.repository.snapshot()

        let refusal: GitRepository.WouldOverwriteChanges? = await #expect(
            throws: GitRepository.WouldOverwriteChanges.self,
        ) {
            try await test.repository.pull(before.incoming[0], of: self.main, head: before.headID)
        }

        #expect(refusal?.files == ["file.txt"])
        #expect(try await test.repository.snapshot().headID == before.headID)
        #expect(!FileManager.default
            .fileExists(atPath: test.directory.appending(path: "file.txt").path(percentEncoded: false)))
    }

    @Test(arguments: [true, false], ["local.json", "Local.json", "local"])
    func `does not replace a file that Git ignores`(hasUnpushedCommit: Bool, ignored: String) async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        try FileManager.default.createDirectory(
            at: test.repository.directory.appending(path: "local"),
            withIntermediateDirectories: true,
        )
        try test.write("theirs", to: "local/settings.json")
        try await test.commitOnGitHub("theirs", changing: "local.json")
        if hasUnpushedCommit {
            try test.write("mine", to: "mine.txt")
            try await test.run("add", "--all")
            try await test.run("commit", "--message", "mine")
        }
        let exclude: URL = test.repository.directory.appending(path: ".git/info/exclude")
        try Data("/\(ignored)\n".utf8).write(to: exclude)
        // With the name of the folder on GitHub, the file is where the folder has to be.
        try test.write("my settings", to: ignored)
        let before: ProjectSnapshot = try await test.repository.snapshot()
        #expect(before.uncommittedCount == 0)

        let refusal: GitRepository.WouldOverwriteChanges? = await #expect(
            throws: GitRepository.WouldOverwriteChanges.self,
        ) {
            try await test.repository.pull(before.incoming[0], of: self.main, head: before.headID)
        }

        // Git itself names the file the way it is written on GitHub.
        #expect(refusal?.files.map { $0.lowercased() } == [ignored.lowercased()])
        #expect(try await test.repository.snapshot().headID == before.headID)
        let settings: URL = test.repository.directory.appending(path: ignored)
        #expect(try String(contentsOf: settings, encoding: .utf8) == "my settings")
    }

    @Test
    func `does not replace an ignored link to a folder`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        let folder: URL = test.repository.directory.appending(path: "vendor")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try await test.commitOnGitHub("theirs", changing: "vendor/a.txt")
        try await test.commit("mine")
        try Data("/vendor\n".utf8).write(to: test.repository.directory.appending(path: ".git/info/exclude"))
        let target: URL = test.parent.url.appending(path: "shared")
        try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        try Data("shared".utf8).write(to: target.appending(path: "a.txt"))
        try? FileManager.default.removeItem(at: folder)
        try FileManager.default.createSymbolicLink(at: folder, withDestinationURL: target)
        let before: ProjectSnapshot = try await test.repository.snapshot()

        let refusal: GitRepository.WouldOverwriteChanges? = await #expect(
            throws: GitRepository.WouldOverwriteChanges.self,
        ) {
            try await test.repository.pull(before.incoming[0], of: self.main, head: before.headID)
        }

        #expect(refusal?.files == ["vendor"])
    }

    @Test
    func `pulls files and folders whose names only change their case`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try FileManager.default.createDirectory(
            at: test.repository.directory.appending(path: "sources"),
            withIntermediateDirectories: true,
        )
        try test.write("code", to: "sources/a.swift")
        // Git cannot tell a file with this name from the newest commit unless the app tells it which one it means.
        try test.write("head", to: "head")
        try await test.commit("first")
        try await test.run("mv", "file.txt", "File.txt")
        try await test.run("mv", "sources", "moved")
        try await test.run("mv", "moved", "Sources")
        try await test.run("commit", "--message", "renamed")
        try await test.run("push", "origin", "main")
        try await test.run("reset", "--hard", "HEAD~1", "--")
        try test.write("mine", to: "mine.txt")
        try await test.run("add", "--all")
        try await test.run("commit", "--message", "mine")
        let before: ProjectSnapshot = try await test.repository.snapshot()

        try await test.repository.pull(before.incoming[0], of: self.main, head: before.headID)

        #expect(try await test.run("log", "--format=%s", "main") == "mine\nrenamed\nfirst")
        #expect(try await test.run("ls-files") == "File.txt\nSources/a.swift\nhead\nmine.txt")
    }

    @Test
    func `pulls when both sides stopped tracking the same file`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try test.write("mine", to: "settings.json")
        try await test.commit("first")
        try await test.run("rm", "--cached", "settings.json")
        try await test.run("commit", "--message", "stopped tracking")
        try await test.run("push", "origin", "main")
        // The same change as another commit, as after merging a pull request.
        try await test.run("commit", "--amend", "--message", "stopped tracking here")
        let before: ProjectSnapshot = try await test.repository.snapshot()

        try await test.repository.pull(before.incoming[0], of: self.main, head: before.headID)

        #expect(try await test.run("log", "--format=%s") == "stopped tracking\nfirst")
        let settings: URL = test.repository.directory.appending(path: "settings.json")
        #expect(try String(contentsOf: settings, encoding: .utf8) == "mine")
    }

    @Test
    func `counts thousands of files that are in the way`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        try await test.commitOnGitHub("theirs", changing: "theirs.txt")
        let folder: URL = test.repository.directory.appending(path: "generated")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for number in 1 ... 4200 {
            try test.write("", to: "generated/\(number)")
        }
        try await test.run("add", "--all")
        try await test.run("commit", "--message", "added")
        try await test.run("rm", "-r", "--cached", "--quiet", "generated")
        try await test.run("commit", "--message", "stopped tracking")
        let before: ProjectSnapshot = try await test.repository.snapshot()

        let refusal: GitRepository.WouldOverwriteChanges? = await #expect(
            throws: GitRepository.WouldOverwriteChanges.self,
        ) {
            try await test.repository.pull(before.incoming[0], of: self.main, head: before.headID)
        }

        #expect(refusal?.files.count == 4200)
    }

    @Test(arguments: [true, false])
    func `names the file that an unpushed commit stopped tracking`(isIgnored: Bool) async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        try await test.commitOnGitHub("theirs", changing: "theirs.txt")
        try test.write("mine", to: "settings.json")
        try await test.run("add", "--all")
        try await test.run("commit", "--message", "added")
        try await test.run("rm", "--cached", "settings.json")
        if isIgnored {
            try test.write("settings.json", to: ".gitignore")
            try await test.run("add", ".gitignore")
        }
        try await test.run("commit", "--message", "stopped tracking")
        let before: ProjectSnapshot = try await test.repository.snapshot()

        let refusal: GitRepository.WouldOverwriteChanges? = await #expect(
            throws: GitRepository.WouldOverwriteChanges.self,
        ) {
            try await test.repository.pull(before.incoming[0], of: self.main, head: before.headID)
        }

        #expect(refusal?.files == ["settings.json"])
        #expect(try await test.repository.snapshot().headID == before.headID)
        #expect(try await test.run("status", "--porcelain") == (isIgnored ? "" : "?? settings.json"))
        let settings: URL = test.repository.directory.appending(path: "settings.json")
        #expect(try String(contentsOf: settings, encoding: .utf8) == "mine")
    }

    @Test
    func `does not pull when an agent committed after the project was shown`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        try await test.commitOnGitHub("theirs", changing: "theirs.txt")
        let shown: ProjectSnapshot = try await test.repository.snapshot()
        try await test.commit("agent")
        let head: Commit.ID? = try await test.repository.snapshot().headID

        await #expect(throws: GitRepository.ChangedMeanwhile.self) {
            try await test.repository.pull(shown.incoming[0], of: self.main, head: shown.headID)
        }
        #expect(try await test.repository.snapshot().headID == head)
    }

    @Test
    func `keeps what someone does while a pull runs into a conflict`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try test.write("first", to: "other.txt")
        try test.write("first", to: "also mine.txt")
        try await test.commit("first")
        try await test.commitOnGitHub("theirs", changing: "file.txt")
        try test.write("mine", to: "also mine.txt")
        try await test.commit("mine")
        let before: ProjectSnapshot = try await test.repository.snapshot()
        let repository: GitRepository = try test.repository(
            running: """
                echo edited > other.txt
                echo edited > 'also mine.txt'
                echo new > new.txt
                git update-ref refs/heads/main "$(git commit-tree -p main -m agent 'main^{tree}')"
                """,
            before: "'diff '*--diff-filter=U*",
        )

        await #expect(throws: GitRepository.PullConflict.self) {
            try await repository.pull(before.incoming[0], of: self.main, head: before.headID)
        }

        #expect(try await test.run("log", "--format=%s", "main") == "agent\nmine\nfirst")
        #expect(try await test.run("status", "--short", "--branch") ==
            "## main\n M \"also mine.txt\"\n M other.txt\n?? new.txt")
        #expect(try await test.run("diff").components(separatedBy: "+edited").count == 3)
    }

    @Test
    func `leaves a conflict alone when undoing it would discard an edit`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try test.write("first", to: "other.txt")
        try await test.commit("first")
        try test.write("theirs", to: "other.txt")
        try await test.commitOnGitHub("theirs", changing: "file.txt")
        try await test.commit("mine")
        let before: ProjectSnapshot = try await test.repository.snapshot()
        let repository: GitRepository = try test.repository(
            running: "echo edited > other.txt",
            before: "'diff '*--diff-filter=U*",
        )

        let failure: GitRepository.UnfinishedRebase? = await #expect(throws: GitRepository.UnfinishedRebase.self) {
            try await repository.pull(before.incoming[0], of: self.main, head: before.headID)
        }

        #expect(failure?.output.contains("other.txt") == true)
        #expect(try String(contentsOf: test.directory.appending(path: "other.txt"), encoding: .utf8) == "edited\n")
        #expect(try await test.run("status").contains("You are currently rebasing"))
    }

    @Test
    func `leaves a rebase the user can abort when only the branch cannot be checked out`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        try await test.commitOnGitHub("theirs", changing: "file.txt")
        try await test.commit("mine")
        let before: ProjectSnapshot = try await test.repository.snapshot()
        let repository: GitRepository = try test.repository(
            running: "touch .git/index.lock",
            before: "'checkout '*|'switch '*",
        )

        await #expect(throws: GitRepository.UnfinishedRebase.self) {
            try await repository.pull(before.incoming[0], of: self.main, head: before.headID)
        }

        try FileManager.default.removeItem(at: test.directory.appending(path: ".git/index.lock"))
        try await test.run("rebase", "--abort")
        #expect(try await test.repository.snapshot() == before)
    }

    @Test(arguments: [true, false])
    func `does not pull into a branch someone switched to while it was checked`(hasUnpushedCommit: Bool) async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        try await test.run("branch", "other")
        try await test.commitOnGitHub("theirs", changing: "theirs.txt")
        if hasUnpushedCommit {
            try await test.commit("mine")
        }
        let before: ProjectSnapshot = try await test.repository.snapshot()
        // The last check that reads what the pull would change.
        let repository: GitRepository = try test.repository(running: "git switch other", before: "'ls-files '*")

        await #expect(throws: GitRepository.ChangedMeanwhile.self) {
            try await repository.pull(before.incoming[0], of: self.main, head: before.headID)
        }

        #expect(try await test.run("log", "--format=%s", "other") == "first")
        #expect(try await test.run("rev-parse", "main") == before.headID)
    }

    @Test
    func `leaves a rebase that someone else started alone`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        try await test.commitOnGitHub("theirs", changing: "file.txt")
        try await test.commit("mine")
        let shown: ProjectSnapshot = try await test.repository.snapshot()
        await #expect(throws: GitFailure.self) {
            try await test.run("rebase", "origin/main")
        }

        await #expect(throws: GitRepository.ChangedMeanwhile.self) {
            try await test.repository.pull(shown.incoming[0], of: self.main, head: shown.headID)
        }
        #expect(try await test.run("status").contains("You are currently rebasing"))
    }

    @Test
    func `leaves a rebase alone that someone else starts at the same moment`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        try await test.commitOnGitHub("theirs", changing: "file.txt")
        try await test.commit("mine")
        let shown: ProjectSnapshot = try await test.repository.snapshot()

        // After the app checked the project.
        let repository: GitRepository = try test.repository(running: "git rebase origin/main", before: "'rebase '*")

        await #expect(throws: GitRepository.ChangedMeanwhile.self) {
            try await repository.pull(shown.incoming[0], of: self.main, head: shown.headID)
        }
        #expect(try await test.run("status").contains("You are currently rebasing"))
    }

    @Test
    func `pulls the first commit into an empty clone`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        try await test.run("push", "origin", "main")
        try await test.run("update-ref", "-d", "HEAD")
        try await test.run("rm", "--cached", "--quiet", "file.txt")
        try FileManager.default.removeItem(at: test.directory.appending(path: "file.txt"))

        let shown: ProjectSnapshot = try await test.repository.snapshot()
        try await test.repository.pull(shown.incoming[0], of: self.main, head: nil)

        #expect(try await test.repository.snapshot().settled.map(\.subject) == ["first"])
    }

    // MARK: - Other branches

    @Test
    func `keeps other branches and detached worktrees out of waiting`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        try await test.run("push", "--set-upstream", "origin", "main")
        try await test.run("switch", "--create", "agent")
        try await test.commit("by an agent")
        try await test.run("switch", "main")
        let worktree: URL = test.parent.url.appending(path: "detached worktree")
        try await test.run("worktree", "add", "--detach", worktree.path(percentEncoded: false))
        try await test.git.run(
            ["commit", "--allow-empty", "--message", "without a branch"],
            in: worktree,
            timeLimit: .seconds(30),
        )

        let snapshot: ProjectSnapshot = try await test.repository.snapshot()
        #expect(snapshot.waiting.isEmpty)
        let subjects: [String: [String]] = Dictionary(uniqueKeysWithValues: snapshot.otherBranches.map { branch in
            (branch.name, branch.commits.map(\.subject))
        })
        #expect(subjects == ["agent": ["by an agent"], "detached worktree": ["without a branch"]])
    }

    @Test
    func `hides commits of other branches that landed under another SHA`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("first")
        try await test.run("push", "--set-upstream", "origin", "main")
        try await test.run("switch", "--create", "agent")
        for name in ["landed", "remaining"] {
            try test.write(name, to: "\(name).txt")
            try await test.run("add", "--all")
            try await test.run("commit", "--message", name)
        }
        try await test.run("switch", "main")
        try await test.commit("meanwhile")
        try await test.run("cherry-pick", "agent~1")

        let snapshot: ProjectSnapshot = try await test.repository.snapshot()
        #expect(snapshot.waiting.map(\.subject) == ["landed", "meanwhile"])
        #expect(snapshot.otherBranches.map { $0.commits.map(\.subject) } == [["remaining"]])

        try await test.run("cherry-pick", "agent")
        #expect(try await test.repository.snapshot().otherBranches.isEmpty)
    }

    // MARK: - Staging and prod

    @Test
    func `releases staging to prod`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.addEnvironments()
        try await test.commit("unreleased")
        try await test.run("push", "origin", "staging")

        let before: Environments.Pair = try await self.environments(of: test)
        #expect(before.state == .ready)
        #expect(before.unreleased.map(\.subject) == ["unreleased"])

        try await test.repository.release(before) { _ in /* The output does not matter here. */ }
        let after: Environments.Pair = try await self.environments(of: test)
        #expect(after.state == .upToDate)
        #expect(after.prodCommit.subject == "unreleased")
    }

    @Test
    func `refuses a release that would drop commits from prod`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.addEnvironments()
        try await test.commit("only on staging")
        try await test.run("push", "origin", "staging")
        try await test.run("switch", "--detach", "HEAD~1")
        try await test.commit("only on prod")
        try await test.run("push", "origin", "HEAD:prod")

        let before: Environments.Pair = try await self.environments(of: test)
        #expect(before.state == .blocked)
        #expect(before.prodOnlyCount == 1)

        await #expect(throws: GitFailure.self) {
            try await test.repository.release(before) { _ in /* The output does not matter here. */ }
        }
        #expect(try await self.environments(of: test).prodCommit.subject == "only on prod")
    }

    @Test
    func `refuses a release after prod was rolled back`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.addEnvironments()
        try await test.commit("bad")
        try await test.run("push", "origin", "staging", "staging:prod")
        try await test.commit("good")
        try await test.run("push", "origin", "staging")
        let confirmed: Environments.Pair = try await self.environments(of: test)
        #expect(confirmed.unreleased.map(\.subject) == ["good"])

        // Someone else rolls prod back, so this clone does not know.
        try await test.git.run(["branch", "--force", "prod", "prod~1"], in: test.gitHub, timeLimit: .seconds(30))

        await #expect(throws: GitRepository.ProdChangedMeanwhile.self) {
            try await test.repository.release(confirmed) { _ in /* The output does not matter here. */ }
        }
        #expect(try await test.subjectOnGitHub(of: "prod") == "first")
    }

    @Test(arguments: [true, false])
    func `finds unpushed staging commits from another branch`(isOnFeature: Bool) async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.addEnvironments()
        try await test.commit("unpushed")
        try await test.run("branch", "feature")
        try await test.run("switch", isOnFeature ? "feature" : "prod")

        #expect(try await self.environments(of: test).unpushed.map(\.subject) == ["unpushed"])
    }

    private func environments(of test: TestRepository) async throws -> Environments.Pair {
        guard case let .used(environments) = try await test.repository.snapshot().environments else {
            throw CancellationError()
        }

        return environments
    }

    // MARK: - Libraries

    @Test
    func `lists library branches until their changes are on main`() async throws {
        let test: TestRepository = try await .init(name: "CoreUtils")
        try await test.commit("first")
        try await test.run("push", "--set-upstream", "origin", "main")
        try await test.run("switch", "--create", "burn")
        try test.write("shared", to: "shared.txt")
        try await test.run("add", "--all")
        try await test.run("commit", "--message", "share it")

        let local: LibraryBranch = try #require(try await test.repository.snapshot().libraryBranches.first)
        #expect(local.name == "burn")
        #expect(local.commits.map(\.subject) == ["share it"])
        #expect(local.unpushedCount == 1)

        try await test.run("push", "origin", "burn")
        #expect(try await test.repository.snapshot().libraryBranches.first?.unpushedCount == 0)

        // The change lands on a main that moved on, so its commit gets a new SHA.
        try await test.run("switch", "main")
        try await test.commit("meanwhile")
        try await test.run("cherry-pick", "burn")
        try await test.run("push", "origin", "main")
        let merged: LibraryBranch = try #require(try await test.repository.snapshot().libraryBranches.first)
        #expect(merged.name == "burn")
        #expect(merged.commits.isEmpty)
    }

    @Test
    func `reads an unchanged project twice in the same order`() async throws {
        let test: TestRepository = try await .init(name: "CoreUtils")
        try await test.commit("first")
        try await test.run("push", "--set-upstream", "origin", "main")
        for name in ["a", "b", "c", "d", "e", "f"] {
            // All are from the same second.
            let commit: String = try await test.run(
                "-c", "user.name=\(name)", "commit-tree", "-p", "main", "-m", name, "main^{tree}",
            )
            try await test.run("branch", name, commit)
        }

        let snapshot: ProjectSnapshot = try await test.repository.snapshot()
        #expect(snapshot.otherBranches.count == 6)
        #expect(snapshot.libraryBranches.map(\.name) == ["a", "b", "c", "d", "e", "f"])
        #expect(try await test.repository.snapshot() == snapshot)
    }

    @Test
    func `compares a library branch only with its own copy on GitHub`() async throws {
        let test: TestRepository = try await .init(name: "CoreUtils")
        try await test.commit("first")
        try await test.run("push", "--set-upstream", "origin", "main")
        try await test.run("switch", "--create", "published")
        try test.write("shared", to: "shared.txt")
        try await test.run("add", "--all")
        try await test.run("commit", "--message", "share it")
        try await test.run("push", "origin", "published")
        // Its commit is on GitHub, but projects cannot use a branch that is not there.
        try await test.run("branch", "local")

        func unpushedCounts() async throws -> [String: Int] {
            let branches: [LibraryBranch] = try await test.repository.snapshot().libraryBranches
            return Dictionary(uniqueKeysWithValues: branches.map { ($0.name, $0.unpushedCount) })
        }
        #expect(try await unpushedCounts() == ["published": 0, "local": 1])

        // Someone rebased the copy on GitHub, so it has the same change under another SHA.
        try await test.run("switch", "main")
        try await test.commit("meanwhile")
        try await test.run("push", "origin", "main")
        try await test.run("cherry-pick", "published")
        try await test.run("push", "--force", "origin", "main:published")
        try await test.run("reset", "--hard", "origin/main")
        #expect(try await unpushedCounts() == ["published": 0, "local": 1])
    }

    @Test
    func `lists library changes that are only on GitHub`() async throws {
        let test: TestRepository = try await .init(name: "CoreUtils")
        try await test.commit("first")
        try await test.run("push", "--set-upstream", "origin", "main")
        try await test.run("switch", "--create", "burn")
        try await test.commit("share it")
        try await test.run("push", "origin", "burn")
        try await test.run("switch", "main")
        try await test.run("branch", "--force", "burn", "main")

        let branch: LibraryBranch = try #require(try await test.repository.snapshot().libraryBranches.first)
        #expect(branch.commits.map(\.subject) == ["share it"])
        #expect(branch.unpushedCount == 0)
    }

    @Test
    func `finds projects that use a library branch`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.commit("no packages")
        #expect(try await test.repository.snapshot().libraryPins.isEmpty)

        // Swift Package Manager indents with two spaces.
        // swiftlint:disable indentation_width
        try test.write(
            """
            {
              "pins" : [
                {
                  "identity" : "alerttoast",
                  "state" : {
                    "branch" : "master",
                    "revision" : "76a1c1793cd3443001c20c6033beb84453b25d9f"
                  }
                },
                {
                  "identity" : "backendutils",
                  "state" : {
                    "branch" : "main",
                    "revision" : "ceb1d6e93cd3443001c20c6033beb84453b25d9f"
                  }
                },
                {
                  "identity" : "coreutils",
                  "state" : {
                    "branch" : "reuse/burn-1",
                    "revision" : "35d2e2283c87dbcfaf6ec096828bb8d8043e0921"
                  }
                }
              ]
            }

            """,
            to: "Package.resolved",
        )
        // swiftlint:enable indentation_width
        try await test.run("add", "--all")
        try await test.run("commit", "--message", "deps: update coreutils")

        let snapshot: ProjectSnapshot = try await test.repository.snapshot()
        #expect(snapshot.libraryPins == [snapshot.headID: [LibraryPin(library: "CoreUtils", branch: "reuse/burn-1")]])
    }

    // MARK: - Commit details

    @Test
    func `reads names, renames and binary files of a real commit`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try test.write("a\n", to: "sp ace.txt")
        try test.write("x\n", to: "q\"uote b/.txt".replacing("/", with: ""))
        try test.write("č\n", to: "žluť.txt")
        try test.write("\0\u{1}", to: "binary")
        try await test.run("add", "--all")
        try await test.run("commit", "--message", "first")
        try await test.run("mv", "sp ace.txt", "new name.txt")
        try test.write("x\ny\n", to: "q\"uote b.txt")
        try test.write("-- x\n", to: "žluť.txt")
        try test.write("\0\u{2}", to: "binary")
        try await test.run("add", "--all")
        try await test.run("commit", "--message", "second\n\nWhy it changed.")

        let commit: Commit = try #require(try await test.repository.snapshot().waiting.first)
        let details: CommitDetails = try await test.repository.details(of: commit)
        #expect(details.body == "Why it changed.")
        let changes: [String: FileDiff.Change] = .init(
            uniqueKeysWithValues: zip(details.files.map(\.path), details.files.map(\.change)),
        )
        #expect(changes == [
            "binary": .modified,
            "new name.txt": .renamed(from: "sp ace.txt"),
            "q\"uote b.txt": .modified,
            "žluť.txt": .modified,
        ])
        #expect(details.files.first { $0.path == "binary" }?.content == .binary)
    }

    @Test
    func `colors a line by what starts far above it`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        let start: [String] = ["let text = \"\"\""] + (1 ... 20).map { "line \($0)" }
        for (subject, lines) in [("first", start), ("second", start + ["for"])] {
            try test.write((lines + ["\"\"\"", ""]).joined(separator: "\n"), to: "a.swift")
            try await test.run("add", "--all")
            try await test.run("commit", "--message", subject)
        }

        let commit: Commit = try #require(try await test.repository.snapshot().waiting.first)
        let colors: SyntaxColors = try #require(try await test.repository.details(of: commit).colors[0])
        #expect(colors.new[22] == [SyntaxToken(text: "for", kind: .string)])
        // Only the lines in the diff are kept.
        #expect(colors.old.keys.sorted() == [19, 20, 21, 22])
    }

    // MARK: - Discovery

    @Test(arguments: [
        ("https://github.com/RiviaCorp/PlantCare.git", "PlantCare"),
        ("https://github.com/RiviaCorp/CoreUtils\n", "CoreUtils"),
        ("git@github.com:riviacorp/riviacorp.com.git", "riviacorp.com"),
        ("https://github.com/Adamekka/Havranov.git", nil),
        ("https://github.com/RiviaCorpFake/App.git", nil),
    ])
    func `recognizes the organization's repositories`(remote: String, name: String?) {
        #expect(Organization.repositoryName(ofRemote: remote) == name)
    }

    @Test
    func `finds only the organization's clones`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try await test.git.run(["init", "personal"], in: test.parent.url, timeLimit: .seconds(30))

        let discovery: GitRepository.Discovery = try await GitRepository.find(
            in: test.parent.url,
            skipping: [],
            git: test.git,
        )
        #expect(discovery.repositories.map(\.name) == ["PlantCare"])
        #expect(discovery.unrelated.map(\.lastPathComponent) == ["personal"])
    }

    @Test
    func `keeps a clone in the list when Git cannot read it`() async throws {
        let test: TestRepository = try await .init(name: "PlantCare")
        try test.write("not a setting", to: ".git/config")

        let discovery: GitRepository.Discovery = try await GitRepository.find(
            in: test.parent.url,
            skipping: [],
            git: test.git,
        )
        #expect(discovery.repositories.map(\.name) == ["PlantCare"])
    }

    @Test(arguments: [
        ("fatal: repository 'https://github.com/RiviaCorp/Gone.git/' not found\nremote: Repository not found.", true),
        ("fatal: unable to access: The requested URL returned error: 403", true),
        ("error: cannot lock ref 'refs/remotes/origin/main': is at 1 but expected 2", false),
        ("fatal: unable to access: The requested URL returned error: 429", false),
        ("fatal: unable to access: LibreSSL SSL_connect: SSL_ERROR_SYSCALL", false),
    ])
    func `gives up only on failures that someone has to fix`(output: String, isPermanent: Bool) {
        #expect(GitFailure(command: "git fetch", output: output).isPermanent == isPermanent)
    }
}
