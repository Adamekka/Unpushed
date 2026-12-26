//
//  GitRepository.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation

nonisolated struct GitRepository: Equatable {
    /// The commits on screen are no longer on their branch, for example because an agent amended them.
    struct ChangedMeanwhile: Error {}
    /// The unpushed commits do not fit on top of the ones on GitHub.
    struct PullConflict: Error {
        let files: [String]
    }

    /// A pull has to rebase, and Git does not do that while tracked files have uncommitted changes.
    struct UncommittedChanges: Error {}

    /// A pull ran into a conflict, and Git could not undo it.
    struct UnfinishedRebase: Error {
        let output: String
    }

    /// A rebase leaves out merges, and one of the unpushed ones has changes of its own.
    struct WouldLoseMergeChanges: Error {
        let files: [String]
    }

    /// The commits on GitHub change files that also have uncommitted changes here or that Git does not track here.
    struct WouldOverwriteChanges: Error {
        let files: [String]
    }

    /// Prod is not where it was when the user confirmed a release.
    struct ProdChangedMeanwhile: Error {}
    struct TooLarge: Error {}

    static let stagingBranch: String = "staging"
    static let prodBranch: String = "prod"
    /// How many settled commits the app lists. All of them can be from one project.
    static let settledCount: Int = 100
    private static let libraryMainBranch: String = "main"

    /// A bigger patch takes gigabytes of memory once split into lines.
    private static let largestPatch: Int = 20_000_000
    /// All lines of the changed files. Reading more of them only for their colors takes seconds.
    private static let largestCompletePatch: Int = 5_000_000
    private static let localTimeLimit: ProcessRunner.TimeLimit = .seconds(30)
    private static let logFormat: [String] = ["-z", "--no-show-signature", "--format=%S%n%H%n%an%n%at%n%ct%n%s"]

    let directory: URL
    /// The name on GitHub. A second clone has a different folder name.
    let name: String
    let git: Git

    // MARK: - Discovery

    struct Discovery {
        var repositories: [GitRepository] = []
        /// Clones that belong to someone else or have no remote.
        var unrelated: Set<URL> = []
    }

    /// Finds the clones of the organization's repositories directly inside `parent`.
    ///
    /// Linked worktrees are left out because their branches already show under the repository they belong to.
    @concurrent
    static func find(in parent: URL, skipping known: Set<URL>, git: Git) async throws -> Discovery {
        let clones: [URL] = try FileManager.default
            .contentsOfDirectory(at: parent, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            .filter { directory in
                var isDirectory: ObjCBool = false
                let gitPath: String = directory.appending(path: ".git").path(percentEncoded: false)
                return !known.contains(directory)
                    && FileManager.default.fileExists(atPath: gitPath, isDirectory: &isDirectory)
                    && isDirectory.boolValue
            }

        let names: [String?] = try await clones.concurrentMap(limit: 8) { directory in
            do {
                let remote: Data = try await git.run(
                    ["remote", "get-url", "origin"],
                    in: directory,
                    timeLimit: self.localTimeLimit,
                )
                return Organization.repositoryName(ofRemote: String(gitOutput: remote))
            } catch let failure as GitFailure {
                // A clone without a remote is not the organization's. One that Git cannot read could be, so it stays in
                // the list, where reading it shows what is wrong.
                return failure.output.contains("No such remote") ? nil : directory.lastPathComponent
            }
        }

        var discovery: Discovery = .init()
        for (directory, name) in zip(clones, names) {
            if let name {
                discovery.repositories.append(Self(directory: directory, name: name, git: git))
            } else {
                discovery.unrelated.insert(directory)
            }
        }
        return discovery
    }

    // MARK: - Reading

    @concurrent
    func snapshot() async throws -> ProjectSnapshot {
        async let status: Status = self.status()
        async let references: References = self.references()
        async let detachedWorktrees: [String: URL] = self.detachedWorktrees()
        return try await self.snapshot(
            status: status,
            references: references,
            detachedWorktrees: detachedWorktrees,
        )
    }

    private func snapshot(
        status: Status,
        references: References,
        detachedWorktrees: [String: URL],
    )
        async throws -> ProjectSnapshot
    {
        let checkout: ProjectSnapshot.Checkout = status.branch.map { name in
            .branch(ProjectSnapshot.LocalBranch(
                name: name,
                isUpstreamSet: references.upstreams[name] == name,
            ))
        } ?? .detached
        let pushed: Commit.ID? = status.branch.flatMap { references.remoteBranches[$0] }

        // Every query names commits instead of branches, so a commit or fetch in the meantime cannot mix two states.
        async let waiting: [Commit] = status.head.asyncMap { head in
            // Pushing a commit also pushes everything it is based on, which this order always lists below it. By date,
            // a
            // merge can bring in an older commit that is based on a newer one further down.
            try await self.log(["--topo-order", head, "--not"] + (pushed.map { [$0] } ?? ["--remotes=origin"]))
        } ?? []
        async let otherBranches: [OtherBranch] = self.otherBranches(
            head: status.head,
            detachedWorktrees: detachedWorktrees,
        )
        async let environments: Environments = self.environments(references: references)
        async let incoming: [Commit] = pushed.asyncMap { pushed in
            try await self.log([pushed] + (status.head.map { ["--not", $0] } ?? []))
        } ?? []
        async let settled: [Commit] = pushed
            .asyncMap { try await self.log(["--max-count=\(Self.settledCount)", $0]) } ?? []

        async let libraryBranches: [LibraryBranch] = self.libraryBranches(references: references)

        var pinningCommits: Set<Commit.ID> = try await Set(otherBranches.map(\.tipID))
        if let head: Commit.ID = status.head {
            pinningCommits.insert(head)
        }
        if case let .used(environments) = try await environments {
            pinningCommits.insert(environments.stagingCommit.id)
        }

        return try await ProjectSnapshot(
            checkout: checkout,
            headID: status.head,
            waiting: waiting,
            incoming: incoming,
            uncommittedCount: status.uncommittedCount,
            otherBranches: otherBranches,
            environments: environments,
            settled: settled,
            libraryPins: self.libraryPins(at: pinningCommits),
            libraryBranches: libraryBranches,
        )
    }

    @concurrent
    func details(of commit: Commit) async throws -> CommitDetails {
        async let body: Data = self.read(["show", "--no-patch", "--no-show-signature", "--format=%b", commit.id])
        async let shownPatch: Data = self.patch(of: commit, contextLines: 3)
        // More lines than any file has. A comment or a string can start far above the lines that are shown.
        async let completePatch: Data = self.patch(of: commit, contextLines: 100_000_000)

        guard try await shownPatch.count <= Self.largestPatch else {
            throw TooLarge()
        }

        let files: [FileDiff] = try await DiffParser.parse(shownPatch)
        let completeFiles: [FileDiff] = try await completePatch.count <= Self.largestCompletePatch
            ? DiffParser.parse(completePatch)
            : files
        let colors: [SyntaxColors?] = try await Array(zip(files, completeFiles))
            .concurrentMap(limit: 4) { file, complete in
                SyntaxColors(of: file, complete: complete)
            }
        return try await CommitDetails(
            body: String(gitOutput: body).trimmingCharacters(in: .whitespacesAndNewlines),
            files: files,
            colors: [FileDiff.ID: SyntaxColors?](uniqueKeysWithValues: zip(files.map(\.id), colors))
                .compactMapValues(\.self),
        )
    }

    private func patch(of commit: Commit, contextLines: Int) async throws -> Data {
        try await self.read([
            // Keeps accented file names readable.
            "-c", "core.quotePath=false",
            // Personal settings can drop the space that marks an unchanged empty line, and there is no option for it.
            "-c", "diff.suppressBlankEmpty=false",
            "show", "--format=", "--no-show-signature", "--patch", "--find-renames",
            // Shows a merge as what it changed on the branch it was merged into.
            "--diff-merges=first-parent",
            // Personal Git settings can change each of these, and the parser depends on them.
            "--no-color", "--no-ext-diff", "--no-textconv", "--src-prefix=a/", "--dst-prefix=b/",
            "--submodule=short", "--unified=\(contextLines)", "--inter-hunk-context=0",
            commit.id,
        ])
    }

    // MARK: - Network

    func fetch() async throws {
        func fetchOnce() async throws {
            // Without pruning, branches deleted on GitHub would count as being there forever, so GitHub Desktop does it
            // too. The first option stops Git from touching `origin/HEAD` when nothing is new. The file watcher would
            // then make the app read every project again. `--no-write-fetch-head` keeps the `FETCH_HEAD` an agent may
            // be
            // about to merge. Personal settings can make Git prune tags too, including the ones that were never pushed.
            try await self.git.run(
                [
                    "-c", "remote.origin.followRemoteHEAD=never",
                    "fetch", "--prune", "--no-prune-tags", "--quiet", "--no-write-fetch-head", "origin",
                ],
                in: self.directory,
                timeLimit: .seconds(60),
            )
        }

        do {
            try await fetchOnce()
        } catch let failure as GitFailure where failure.output.contains("cannot lock ref") {
            // T3 Code or an agent fetched at the same moment and moved the branches first.
            try await fetchOnce()
        }
    }

    /// Puts the unpushed commits on top of `commit` from GitHub. When Git cannot do that, everything stays as it was.
    ///
    /// `commit` is the newest listed one on GitHub. The user has not seen a later one yet. `head` is the newest listed
    /// one on this Mac. A later one can be from an agent that still works on it.
    func pull(_ commit: Commit, of branch: ProjectSnapshot.LocalBranch, head: Commit.ID?) async throws {
        guard try await self.isOnGitHub(commit, branch: branch.name) else {
            throw ChangedMeanwhile()
        }

        // What to report when Git refused to start. It then changed nothing.
        func refusal(_ error: any Error) -> any Error {
            guard let output: String = (error as? GitFailure)?.output else {
                return error
            }

            // The rest is "You have unstaged changes" or "Your index contains uncommitted changes".
            if output.contains("cannot rebase: You") {
                return UncommittedChanges()
            }
            // Below these lines, Git lists the files with a tab in front.
            guard
                output.contains("files would be overwritten by ") || output.contains("would lose untracked files") else
            {
                return error
            }

            let files: [String] = output
                .split(whereSeparator: \.isNewline)
                .filter { $0.hasPrefix("\t") }
                .map { String($0.dropFirst()) }
            return files.isEmpty ? error : WouldOverwriteChanges(files: files)
        }

        func rebase(_ head: Commit.ID) async throws {
            do {
                try await self.git.run(
                    [
                        "rebase",
                        // Applying the stash can fail as well, and an agent may be editing these files.
                        "--no-autostash",
                        // Personal settings can make Git move other branches too, and create the merges again.
                        "--no-update-refs",
                        "--no-rebase-merges",
                        // Keeps the age of the commits, which also tells which thread made them.
                        "--committer-date-is-author-date",
                        commit.id,
                    ],
                    in: self.directory,
                    timeLimit: .unlimited,
                )
            } catch {
                // During a rebase no branch is checked out. With one, Git refused to start, and there is nothing to
                // undo.
                guard try await self.status().branch == nil else {
                    throw refusal(error)
                }

                // An agent started its own rebase after the check above, and that one is not the app's to undo.
                if (error as? GitFailure)?.output.contains("already a rebase-") == true {
                    throw ChangedMeanwhile()
                }

                // Without the names, Git's own message still tells about the conflict.
                let conflicts: Data? = try? await self.read(["diff", "--name-only", "--diff-filter=U", "-z"])
                do {
                    // `git rebase --abort` would also discard what someone edited since the pull started, and commits
                    // they added to the branch. It has to work until the branch is back, because it is what the user is
                    // told to run when a step fails. `git switch` refuses to work during a rebase.
                    for arguments in [
                        ["reset", "--merge", head], ["checkout", branch.name, "--"], ["rebase", "--quit"],
                    ] {
                        try await self.git.run(arguments, in: self.directory, timeLimit: .unlimited)
                    }
                } catch let failure as GitFailure {
                    throw UnfinishedRebase(output: failure.output)
                }
                let files: [String] = (conflicts ?? Data()).split(separator: 0).map { String(gitOutput: $0) }
                throw files.isEmpty ? refusal(error) : PullConflict(files: files)
            }
        }

        let hasUnpushed: Bool = try await head.asyncMap { try await self.count([$0, "--not", commit.id]) > 0 } ?? false
        if hasUnpushed, let head {
            // Everything that differs from what Git itself makes of the merge, such as a solved conflict.
            let changes: Data = try await self.read(
                [
                    "log", "-z", "--no-show-signature", "--format=", "--name-only", "--merges", "--remerge-diff",
                    "\(commit.id)..\(head)", "--",
                ],
            )
            let files: [String] = Set(changes.split(separator: 0).map { String(gitOutput: $0) }).sorted()
            guard files.isEmpty else {
                throw WouldLoseMergeChanges(files: files)
            }
        }
        if let head {
            let files: [String] = hasUnpushed
                ? try await self.untrackedFiles(inTheWayOfRebasing: head, onto: commit.id)
                : try await self.deletedFiles(changedBetween: head, and: commit.id)
            guard files.isEmpty else {
                throw WouldOverwriteChanges(files: files)
            }
        }
        // Comes last, because an agent can switch to another branch or commit while the checks above run.
        let status: Status = try await self.status()
        guard status.branch == branch.name, status.head == head else {
            throw ChangedMeanwhile()
        }

        // Stopped halfway, Git would leave the project between two states. Neither Stop nor a time limit reaches a task
        // of its own.
        try await Task {
            if hasUnpushed, let head {
                try await rebase(head)
            } else {
                do {
                    // Unlike a rebase, this works while other files have uncommitted changes. Personal settings can
                    // make
                    // Git stash the ones in the way, and applying the stash can fail. Git would also replace a file it
                    // ignores, such as local settings, without a word.
                    try await self.git.run(
                        ["merge", "--ff-only", "--no-autostash", "--no-overwrite-ignore", "--quiet", commit.id],
                        in: self.directory,
                        timeLimit: .unlimited,
                    )
                } catch {
                    throw refusal(error)
                }
            }
        }.value
    }

    /// The files whose deletion is not committed that moving from `head` to `commit` would bring back without a word.
    private func deletedFiles(changedBetween head: Commit.ID, and commit: Commit.ID) async throws -> [String] {
        let deleted: Data = try await self.read(["ls-files", "--deleted", "-z"])
        let changed: Data = try await self.read(
            ["diff", "--name-only", "--no-renames", "--diff-filter=d", "-z", head, commit, "--"],
        )
        return Set(deleted.split(separator: 0))
            .intersection(changed.split(separator: 0))
            .map { String(gitOutput: $0) }
            .sorted()
    }

    /// The files Git does not track that a rebase of `head` onto `commit` would replace.
    ///
    /// Git refuses to replace them only when it does not ignore them, and for a rebase that cannot be changed. An
    /// ignored file can hold local settings.
    @concurrent
    private func untrackedFiles(inTheWayOfRebasing head: Commit.ID, onto commit: Commit.ID) async throws -> [String] {
        func existingPart(of path: String) throws -> String? {
            // Git replaces the first part that is not a folder. When a part is missing, there is nothing to replace.
            var part: String = ""
            for name in path.split(separator: "/") {
                part += part.isEmpty ? name : "/" + name
                let attributes: [FileAttributeKey: Any]
                do {
                    // Unlike `fileExists`, this does not follow links.
                    attributes = try FileManager.default
                        .attributesOfItem(atPath: self.directory.appending(path: part).path(percentEncoded: false))
                } catch CocoaError.fileReadNoSuchFile {
                    return nil
                }

                if attributes[.type] as? FileAttributeType != .typeDirectory {
                    return part
                }
            }
            return part
        }

        let added: Data = try await self.read(
            ["diff", "--name-only", "--no-renames", "--diff-filter=A", "-z", head, commit, "--"],
        )
        // The unpushed commits are applied again one by one, also those whose files a later one stopped tracking.
        let written: Data = try await self.read(
            [
                "log", "-z", "--no-show-signature", "--format=", "--name-only", "--no-renames", "--diff-filter=AMT",
                "\(commit)..\(head)", "--",
            ],
        )
        let existing: [String] = try Set(
            (added + written).split(separator: 0).compactMap { try existingPart(of: String(gitOutput: $0)) },
        ).sorted()

        var untracked: Set<String> = []
        // `Process` crashes with more than 4,096 arguments.
        for start in stride(from: 0, to: existing.count, by: 1000) {
            let output: Data = try await self.read(
                // Without `icase`, Git misses a file whose name differs only in case, which is the same one on a Mac.
                ["ls-files", "--others", "-z", "--"] + existing[start...].prefix(1000).map { ":(icase,literal)\($0)" },
            )
            untracked.formUnion(output.split(separator: 0).map { String(gitOutput: $0) })
        }
        return untracked.sorted()
    }

    /// The names of the checks that run before a push, such as tests. Empty when there are none, or when they are not
    /// installed in this clone.
    func prePushChecks() async throws -> [String] {
        let path: Data = try await self.read(["rev-parse", "--git-path", "hooks/pre-push"])
        let hook: URL = .init(
            filePath: String(gitOutput: path).trimmingCharacters(in: .newlines),
            relativeTo: self.directory,
        )
        guard
            Lefthook.isUsed(in: self.directory),
            FileManager.default.isExecutableFile(atPath: hook.path(percentEncoded: false)) else
        {
            return []
        }

        return try await Lefthook.prePushCommands(in: self.directory, environment: self.git.environment)
    }

    /// Pushes exactly `commit`, so work an agent commits after the list was shown stays unpushed.
    func push(
        _ commit: Commit,
        of branch: ProjectSnapshot.LocalBranch,
        onOutput: @escaping @Sendable (Data) async -> Void,
    )
        async throws
    {
        assert(branch.name != Self.prodBranch, "Prod only changes through a confirmed release.")
        guard try await self.count([commit.id, "--not", "refs/heads/\(branch.name)"]) == 0 else {
            throw ChangedMeanwhile()
        }

        try await self.push(commit, to: branch.name, for: .push, onOutput: onOutput)
        if !branch.isUpstreamSet {
            // `git push --set-upstream` needs a branch as its source and does nothing for a commit.
            try await self.read(["branch", "--set-upstream-to=origin/\(branch.name)", branch.name])
        }
    }

    /// Moves prod on GitHub forward to staging. Without force, Git refuses if that would drop a commit from prod.
    func release(
        _ environments: Environments.Pair,
        onOutput: @escaping @Sendable (Data) async -> Void,
    )
        async throws
    {
        // After a rollback of prod, the same push would also release the commits that were rolled back.
        try await self.fetch()
        guard try await self.references().remoteBranches[Self.prodBranch] == environments.prodCommit.id else {
            throw ProdChangedMeanwhile()
        }

        try await self.push(environments.stagingCommit, to: Self.prodBranch, for: .release, onOutput: onOutput)
    }

    /// Asks GitHub whether its `branch` has `commit`.
    func isOnGitHub(_ commit: Commit, branch: String) async throws -> Bool {
        try await self.fetch()
        guard let tip: Commit.ID = try await self.references().remoteBranches[branch] else {
            return false
        }

        return try await self.count([commit.id, "--not", tip]) == 0
    }

    private func push(
        _ commit: Commit,
        to remoteBranch: String,
        for purpose: Lefthook.Purpose,
        onOutput: @escaping @Sendable (Data) async -> Void,
    )
        async throws
    {
        func push(addingEnvironment additions: [String: String]) async throws {
            try await self.git.stream(
                // Personal settings can make Git push tags too, which the user has not seen.
                ["push", "--no-follow-tags", "origin", "\(commit.id):refs/heads/\(remoteBranch)"],
                in: self.directory,
                addingEnvironment: additions,
                onOutput: onOutput,
            )
        }

        if Lefthook.isUsed(in: self.directory) {
            try await Lefthook.withLiveOutput(for: purpose, push)
        } else {
            try await push(addingEnvironment: [:])
        }
    }

    // MARK: - Queries

    private struct Status {
        /// `nil` in a repository without commits.
        let head: Commit.ID?
        /// `nil` when no branch is checked out.
        let branch: String?
        let uncommittedCount: Int
    }

    private struct References {
        /// The newest commit of each branch on this Mac.
        let localBranches: [String: Commit.ID]
        /// The newest commit of each branch on GitHub.
        let remoteBranches: [String: Commit.ID]
        /// The branch on GitHub each local branch tracks. Branches tracking another remote are left out.
        let upstreams: [String: String]
    }

    @discardableResult
    private func read(_ arguments: [String]) async throws -> Data {
        try await self.git.run(arguments, in: self.directory, timeLimit: Self.localTimeLimit)
    }

    private func status() async throws -> Status {
        let output: Data = try await self.read(["status", "--porcelain=v2", "--branch", "-z", "--no-renames"])
        var head: Commit.ID? = nil
        var branch: String? = nil
        var uncommittedCount: Int = 0
        for entry in output.split(separator: 0).map({ String(gitOutput: $0) }) {
            if entry.hasPrefix("# branch.oid ") {
                let id: String = .init(entry.dropFirst("# branch.oid ".count))
                head = id == "(initial)" ? nil : id
            } else if entry.hasPrefix("# branch.head ") {
                let name: String = .init(entry.dropFirst("# branch.head ".count))
                branch = name == "(detached)" ? nil : name
            } else if !entry.hasPrefix("#") {
                uncommittedCount += 1
            }
        }
        return Status(head: head, branch: branch, uncommittedCount: uncommittedCount)
    }

    private func references() async throws -> References {
        let output: Data = try await self.read([
            "for-each-ref",
            "--format=%(refname)%00%(objectname)%00%(upstream:remotename)%00%(upstream:remoteref)",
            "refs/heads", "refs/remotes/origin",
        ])
        var localBranches: [String: Commit.ID] = [:]
        var remoteBranches: [String: Commit.ID] = [:]
        var upstreams: [String: String] = [:]
        for line in String(gitOutput: output).split(separator: "\n") {
            let fields: [Substring] = line.split(separator: "\0", omittingEmptySubsequences: false)
            if fields[0].hasPrefix("refs/remotes/origin/") {
                remoteBranches[String(fields[0].dropFirst("refs/remotes/origin/".count))] = String(fields[1])
                continue
            }

            let branch: String = .init(fields[0].dropFirst("refs/heads/".count))
            localBranches[branch] = String(fields[1])
            if fields[2] == "origin" {
                upstreams[branch] = String(fields[3].dropFirst("refs/heads/".count))
            }
        }
        return References(localBranches: localBranches, remoteBranches: remoteBranches, upstreams: upstreams)
    }

    /// Worktrees with no branch checked out, by the commit they are on.
    private func detachedWorktrees() async throws -> [String: URL] {
        let output: Data = try await self.read(["worktree", "list", "--porcelain", "-z"])
        // An empty field ends each worktree.
        let worktrees: [ArraySlice<String>] = output.split(separator: 0, omittingEmptySubsequences: false)
            .map { String(gitOutput: $0) }
            .split(separator: "")
        var directories: [String: URL] = [:]
        for fields in worktrees where fields.contains("detached") {
            guard
                let path: Substring = fields.lazy.compactMap({ $0.wholeMatch(of: /worktree (.+)/)?.output.1 }).first,
                let head: Substring = fields.lazy.compactMap({ $0.wholeMatch(of: /HEAD (.+)/)?.output.1 }).first else
            {
                continue
            }

            directories[String(head)] = URL(filePath: String(path), directoryHint: .isDirectory)
        }
        return directories
    }

    private func otherBranches(head: Commit.ID?, detachedWorktrees: [String: URL]) async throws -> [OtherBranch] {
        let entries: [(source: String, commit: Commit)] = try await self.logWithSources(
            ["--branches"] + detachedWorktrees.keys + ["--not", "--remotes=origin"] + (head.map { [$0] } ?? []),
        )
        let branches: [OtherBranch] = try await Array(Dictionary(grouping: entries, by: \.source))
            .concurrentMap(limit: 4) { source, entries in
                let tip: Commit.ID = entries[0].commit.id
                let unlanded: Set<Commit.ID>? = try await head.asyncMap { head in
                    try await Set(self.unlanded(from: tip, on: head).map(\.id))
                }
                return OtherBranch(
                    location: detachedWorktrees[source].map { .detachedWorktree($0) } ?? .branch(source),
                    tipID: tip,
                    commits: entries.map(\.commit).filter { unlanded?.contains($0.id) ?? true },
                )
            }
        return branches
            .filter { !$0.commits.isEmpty }
            .sorted { $0.commits[0].date > $1.commits[0].date }
    }

    /// The commits of `tip` whose changes `base` lacks.
    ///
    /// Agents rebase a branch and leave the old commits behind. Comparing patches recognizes what already landed under
    /// another SHA. A merge has no patch of its own, so it is left out.
    private func unlanded(from tip: Commit.ID, on base: Commit.ID) async throws -> [Commit] {
        try await self.log(["--cherry-pick", "--right-only", "--no-merges", "\(base)...\(tip)"])
    }

    private func environments(references: References) async throws -> Environments {
        guard
            let staging: Commit.ID = references.remoteBranches[Self.stagingBranch],
            let prod: Commit.ID = references.remoteBranches[Self.prodBranch] else
        {
            return .notUsed
        }

        async let stagingCommits: [Commit] = self.log(["--max-count=1", staging])
        async let unpushed: [Commit] = references.localBranches[Self.stagingBranch].asyncMap { local in
            try await self.log([local, "--not", staging])
        } ?? []
        async let unreleased: [Commit] = self.log([staging, "--not", prod])
        async let prodOnlyCount: Int = self.count([prod, "--not", staging])
        async let released: [Commit] = self.log(["--max-count=5", prod])
        return try await .used(Environments.Pair(
            stagingCommit: stagingCommits[0],
            prodCommit: released[0],
            unpushed: unpushed,
            unreleased: unreleased,
            prodOnlyCount: prodOnlyCount,
            released: released,
        ))
    }

    private func libraryBranches(references: References) async throws -> [LibraryBranch] {
        guard
            Organization.libraries.contains(self.name),
            // There is nothing to compare with before the first fetch.
            let main: Commit.ID = references.remoteBranches[Self.libraryMainBranch] else
        {
            return []
        }

        let names: Set<String> = .init(references.localBranches.keys)
            .union(references.remoteBranches.keys)
            .subtracting([Self.libraryMainBranch, "HEAD"])
        return try await Array(names).concurrentMap(limit: 4) { name in
            let local: Commit.ID? = references.localBranches[name]
            let remote: Commit.ID? = references.remoteBranches[name]
            let localCommits: [Commit] = try await local.asyncMap { try await self.unlanded(from: $0, on: main) } ?? []
            let remoteCommits: [Commit] = local == remote
                ? localCommits
                : try await remote.asyncMap { try await self.unlanded(from: $0, on: main) } ?? []
            // Projects download the branch by its name, so its commits on another branch do not help them.
            let unpushed: [Commit]
            if let local, let remote, local != remote {
                let missing: Set<Commit.ID> = try await Set(self.unlanded(from: local, on: remote).map(\.id))
                unpushed = localCommits.filter { missing.contains($0.id) }
            } else {
                unpushed = remote == nil ? localCommits : []
            }
            // An agent's branch can be ahead of its copy here, for example when another worktree pushed it.
            return LibraryBranch(
                name: name,
                commits: unpushed.isEmpty ? remoteCommits : localCommits,
                unpushedCount: unpushed.count,
            )
        }
    }

    /// The libraries each commit uses from another branch than main, according to its `Package.resolved` files.
    private func libraryPins(at commits: Set<Commit.ID>) async throws -> [Commit.ID: [LibraryPin]] {
        guard !commits.isEmpty else {
            // Without a commit, Git would search the uncommitted files.
            return [:]
        }

        let output: Data = try await self.git.run(
            ["grep", "--no-color", "--no-line-number", "-z", "-e", #""identity""#, "-e", #""branch""#] + commits + [
                "--",
                "*Package.resolved",
            ],
            in: self.directory,
            timeLimit: Self.localTimeLimit,
            // Git reports finding nothing as 1.
            successStatuses: [0, 1],
        )
        return Self.libraryPins(inSearchResult: String(gitOutput: output))
    }

    /// Reads lines such as `<commit>:<path>\0"identity" : "coreutils",`, where a package's branch follows its identity.
    static func libraryPins(inSearchResult result: String) -> [Commit.ID: [LibraryPin]] {
        var pins: [Commit.ID: [LibraryPin]] = [:]
        var library: String? = nil
        for line in result.split(separator: "\n") {
            guard
                let match: Regex<(Substring, Substring, Substring, Substring)>.Match = line
                    .wholeMatch(of: /([0-9a-f]+):[^\0]*\0\s*"(identity|branch)" : "(.*)",?/) else
            {
                continue
            }

            let commit: String = .init(match.output.1)
            let value: String = .init(match.output.3)
            if match.output.2 == "identity" {
                library = Organization.libraries.first { $0.lowercased() == value }
            } else if let library, value != Self.libraryMainBranch {
                let pin: LibraryPin = .init(library: library, branch: value)
                // An app and its packages can each have a file.
                if pins[commit]?.contains(pin) != true {
                    pins[commit, default: []].append(pin)
                }
            }
        }
        return pins
    }

    private func count(_ revisions: [String]) async throws -> Int {
        let output: Data = try await self.read(["rev-list", "--count"] + revisions + ["--"])
        guard let count: Int = .init(String(gitOutput: output).trimmingCharacters(in: .newlines)) else {
            throw GitFailure(command: "git rev-list --count", output: "Git did not print a number.")
        }

        return count
    }

    private func log(_ revisions: [String]) async throws -> [Commit] {
        try await self.logWithSources(revisions).map(\.commit)
    }

    private func logWithSources(_ revisions: [String]) async throws -> [(source: String, commit: Commit)] {
        let output: Data = try await self.read(["log"] + Self.logFormat + revisions + ["--"])
        return try output.split(separator: 0).map { entry in
            let fields: [String] = String(gitOutput: entry)
                .split(separator: "\n", maxSplits: 5, omittingEmptySubsequences: false)
                .map(String.init)
            guard
                fields.count == 6,
                let authorSeconds: TimeInterval = .init(fields[3]),
                let seconds: TimeInterval = .init(fields[4]) else
            {
                throw GitFailure(command: "git log", output: "Git printed an entry the app cannot read.")
            }

            return (
                fields[0],
                Commit(
                    id: fields[1],
                    repository: self.directory,
                    author: fields[2],
                    authorDate: Date(timeIntervalSince1970: authorSeconds),
                    date: Date(timeIntervalSince1970: seconds),
                    subject: fields[5],
                ),
            )
        }
    }
}
