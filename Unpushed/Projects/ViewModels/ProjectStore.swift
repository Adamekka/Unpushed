//
//  ProjectStore.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation
import Observation
import OSLog

@Observable
final class ProjectStore {
    enum Phase {
        case failed(Problem)
        case ready
        case starting
    }

    enum FetchState {
        case failed([Problem])
        case fetched(Date)
        case fetching
        case notFetched
    }

    private static let fetchInterval: Duration = .seconds(600)

    private(set) var phase: Phase = .starting
    private(set) var projects: [Project] = []
    private(set) var fetchState: FetchState = .notFetched
    var selection: ListSelection? = .environments
    /// The last push or release of each project since the app started.
    private(set) var pushRuns: [Project.ID: PushRun] = [:]
    private(set) var isPreparingRelease: Bool = false
    var releaseCandidate: ReleaseCandidate? = nil
    var t3CodeProblem: Problem? = nil

    @ObservationIgnored private let codeDirectory: URL
    @ObservationIgnored private let readLoginEnvironment: () async throws -> [String: String]
    @ObservationIgnored private let logger: Logger = .init(subsystem: "com.adamekka.Unpushed", category: "projects")
    @ObservationIgnored private var loginEnvironment: [String: String] = [:]
    @ObservationIgnored private var unrelatedClones: Set<URL> = []
    @ObservationIgnored private var watcher: RepositoryWatcher? = nil
    @ObservationIgnored private var refreshes: [Project.ID: Task<Void, Never>] = [:]
    @ObservationIgnored private var changedWhileRefreshing: Set<Project.ID> = []
    @ObservationIgnored private var actions: [Project.ID: Task<ReleaseCandidate?, any Error>] = [:]
    /// The action behind each project's problem.
    @ObservationIgnored private var failedActions: [Project.ID: Action] = [:]
    /// Projects whose last fetch failed in a way that waiting does not fix. Only a manual refresh tries them again.
    @ObservationIgnored private var pausedFetches: [Project.ID: Problem] = [:]
    /// Set by a manual refresh, which includes the paused projects.
    @ObservationIgnored private var isFullFetchRequested: Bool = false
    @ObservationIgnored private var lastFullRefresh: ContinuousClock.Instant? = nil

    init() {
        self.codeDirectory = Organization.codeDirectory
        self.readLoginEnvironment = LoginShell.environment
    }

    // MARK: - Lists

    /// Projects with unpushed commits, the most recently changed first.
    var waiting: [(project: Project, snapshot: ProjectSnapshot)] {
        self.loaded
            .filter { !$0.snapshot.waiting.isEmpty }
            .sorted { $0.snapshot.waiting[0].date > $1.snapshot.waiting[0].date }
    }

    /// Projects with staging and prod branches.
    var withEnvironments: [(project: Project, environments: Environments.Pair)] {
        self.loadedOnce
            .compactMap { project, snapshot in
                switch snapshot.environments {
                    case .notUsed:
                        nil

                    case let .used(environments):
                        (project, environments)
                }
            }
            .sorted { first, second in
                // Releases waiting for a decision come before projects with nothing to do.
                let isFirstUpToDate: Bool = first.environments.state == .upToDate
                let isSecondUpToDate: Bool = second.environments.state == .upToDate
                return isFirstUpToDate == isSecondUpToDate
                    ? first.project.name.localizedStandardCompare(second.project.name) == .orderedAscending
                    : isSecondUpToDate
            }
    }

    /// Projects with unpushed commits outside the checked-out branch.
    var withOtherBranches: [(project: Project, snapshot: ProjectSnapshot)] {
        self.loaded
            .filter { !$0.snapshot.otherBranches.isEmpty }
            .sorted { $0.snapshot.otherBranches[0].commits[0].date > $1.snapshot.otherBranches[0].commits[0].date }
    }

    /// The newest pushed commits of all projects.
    var settled: [(project: Project, commit: Commit)] {
        var seen: Set<Commit.ID> = []
        return self.loaded
            .flatMap { project, snapshot in snapshot.settled.map { (project, $0) } }
            .sorted { $0.1.date > $1.1.date }
            // Two clones of one repository have the same commits.
            .filter { seen.insert($0.1.id).inserted }
            .prefix(GitRepository.settledCount)
            .map { ($0.0, $0.1) }
    }

    /// Library branches that are not on main yet, or that a project still uses. The ones in use come first.
    var libraryBranches: [TrackedLibraryBranch] {
        var users: [LibraryPin: Set<TrackedLibraryBranch.User>] = [:]
        func addUser(_ branchName: String, at commit: Commit.ID, of project: Project, _ snapshot: ProjectSnapshot) {
            for pin in snapshot.libraryPins[commit] ?? [] {
                users[pin, default: []].insert(.init(projectName: project.name, branchName: branchName))
            }
        }
        for (project, snapshot) in self.loaded {
            for (branchName, commit) in snapshot.branchTips {
                addUser(branchName, at: commit, of: project, snapshot)
            }
        }
        // The next release sends staging on GitHub to prod. It is one branch, no matter how many clones there are.
        for (project, snapshot) in self.loadedOnce {
            if case let .used(environments) = snapshot.environments {
                addUser(GitRepository.stagingBranch, at: environments.stagingCommit.id, of: project, snapshot)
            }
        }

        var branches: [TrackedLibraryBranch] = []
        for (project, snapshot) in self.loadedOnce where Organization.libraries.contains(project.repository.name) {
            let library: String = project.repository.name
            let existing: [String: LibraryBranch] = .init(
                uniqueKeysWithValues: zip(snapshot.libraryBranches.map(\.name), snapshot.libraryBranches),
            )
            let used: [String] = users.keys.filter { $0.library == library }.map(\.branch)
            let unmerged: [String] = snapshot.libraryBranches.filter { !$0.commits.isEmpty }.map(\.name)
            for name in Set(unmerged).union(used) {
                let pin: LibraryPin = .init(library: library, branch: name)
                let sortedUsers: [TrackedLibraryBranch.User] = (users[pin] ?? []).sorted { first, second in
                    (first.projectName, first.branchName) < (second.projectName, second.branchName)
                }
                branches.append(TrackedLibraryBranch(
                    pin: pin,
                    project: project,
                    branch: existing[name],
                    users: sortedUsers,
                ))
            }
        }
        return branches.sorted { first, second in
            if first.users.isEmpty != second.users.isEmpty {
                second.users.isEmpty
            } else if first.newestDate != second.newestDate {
                first.newestDate > second.newestDate
            } else {
                // Merged and missing branches have no date of their own. Without this they would change places.
                (first.pin.library, first.pin.branch) < (second.pin.library, second.pin.branch)
            }
        }
    }

    var unreadable: [(project: Project, problem: Problem)] {
        self.projects.compactMap { project in
            switch project.state {
                case .loaded:
                    nil

                case let .unreadable(problem):
                    (project, problem)
            }
        }
    }

    private var loaded: [(project: Project, snapshot: ProjectSnapshot)] {
        self.projects.compactMap { project in project.snapshot.map { (project, $0) } }
    }

    /// One clone of each repository, for lists where a second clone would only repeat the first.
    private var loadedOnce: [(project: Project, snapshot: ProjectSnapshot)] {
        Dictionary(grouping: self.loaded, by: \.project.repository.name)
            .values
            .compactMap { clones in clones.first { $0.project.name == $0.project.repository.name } ?? clones.first }
    }

    // MARK: - Loading

    /// Loads everything, then keeps checking GitHub until the task is cancelled.
    func run() async {
        await self.start()
        while await (try? Task.sleep(for: Self.fetchInterval)) != nil {
            await self.fetch()
        }
    }

    func start() async {
        self.phase = .starting
        do {
            self.loginEnvironment = try await self.readLoginEnvironment()
            try await self.discover(skipping: [])
            self.phase = .ready
        } catch is CancellationError {
            return
        } catch {
            self.logger.error("Startup failed: \(String(describing: error), privacy: .public)")
            self.phase = .failed(Problem(title: "Unpushed could not start", error: error))
            return
        }

        await self.fetch()
    }

    /// Looks at every clone again and asks GitHub for new commits in every project.
    func refreshEverything() async {
        switch self.phase {
            case .failed:
                await self.start()

            case .ready:
                await self.discoverAndRefresh(skipping: [])
                // A round that is already running skips the paused projects, so it repeats with all of them.
                self.isFullFetchRequested = true
                await self.fetch()

            case .starting:
                break
        }
    }

    /// Catches up on what the file watcher does not see: new clones and edited files.
    func refreshAfterActivation() async {
        guard case .ready = self.phase else {
            return
        }

        // Switching between apps can happen every few seconds, and a full refresh starts a few hundred Git processes.
        if
            let lastFullRefresh: ContinuousClock.Instant = self.lastFullRefresh,
            lastFullRefresh.duration(to: .now) < .seconds(30)
        {
            return
        }

        await self.discoverAndRefresh(skipping: self.unrelatedClones.union(self.projects.map(\.id)))
    }

    private func discoverAndRefresh(skipping known: Set<URL>) async {
        do {
            let existing: Set<Project.ID> = .init(self.projects.map(\.id))
            try await self.discover(skipping: known)
            await self.refresh(existing)
        } catch is CancellationError {
            // The window closed.
        } catch {
            self.logger.error("Finding projects failed: \(String(describing: error), privacy: .public)")
            self.phase = .failed(Problem(title: "Could not look for projects", error: error))
        }
    }

    /// Updates the list of projects. Clones in `known` keep their place without asking Git whose they are.
    private func discover(skipping known: Set<URL>) async throws {
        self.lastFullRefresh = .now
        // Reading all projects takes a few seconds, and an agent can commit in one that was read already. A new watcher
        // starts from here, so it reports that commit.
        let start: RepositoryWatcher.EventID = RepositoryWatcher.latestEvent
        let discovery: GitRepository.Discovery = try await GitRepository.find(
            in: self.codeDirectory,
            skipping: known,
            git: Git(loginEnvironment: self.loginEnvironment),
        )
        let names: [URL: String] = .init(
            uniqueKeysWithValues: discovery.repositories.map { ($0.directory, $0.name) },
        )

        func isCurrent(_ project: Project) -> Bool {
            known.contains(project.id)
                ? FileManager.default.fileExists(atPath: project.id.appending(path: ".git").path(percentEncoded: false))
                : names[project.id] == project.repository.name
        }

        let currentIDs: Set<Project.ID> = .init(self.projects.filter(isCurrent).map(\.id))
        let added: [Project] = try await discovery.repositories
            .filter { !currentIDs.contains($0.directory) }
            .concurrentMap(limit: 6) { try await Project(repository: $0, state: Self.load($0)) }

        // Another discovery can have finished while this one loaded.
        let before: Set<Project.ID> = .init(self.projects.map(\.id))
        self.projects.removeAll { !isCurrent($0) }
        let kept: Set<Project.ID> = .init(self.projects.map(\.id))
        self.projects += added.filter { !kept.contains($0.id) }
        self.unrelatedClones = self.unrelatedClones.intersection(known).union(discovery.unrelated)

        let after: Set<Project.ID> = .init(self.projects.map(\.id))
        self.pausedFetches = self.pausedFetches.filter { after.contains($0.key) }
        if self.watcher == nil || before != after {
            self.watcher = RepositoryWatcher(directories: Array(after), since: start) { [weak self] changed in
                Task {
                    await self?.refresh(changed)
                }
            }
        }
    }

    private func refresh(_ ids: Set<Project.ID>) async {
        // Refreshing one project never throws.
        _ = try? await Array(ids).concurrentMap(limit: 6) { await self.refresh($0) }
    }

    /// Reads a project again. When this returns, the list shows its state from after the call.
    private func refresh(_ id: Project.ID) async {
        if let running: Task<Void, Never> = self.refreshes[id] {
            self.changedWhileRefreshing.insert(id)
            await running.value
            return
        }

        // A task of its own, so stopping whatever asked for the refresh cannot leave the project half read.
        let refresh: Task<Void, Never> = .init {
            defer { self.refreshes[id] = nil }
            repeat {
                self.changedWhileRefreshing.remove(id)
                guard
                    let repository: GitRepository = self.projects.first(where: { $0.id == id })?.repository,
                    let state: Project.State = try? await Self.load(repository) else
                {
                    return
                }

                self.update(id) { $0.state = state }
                self.dropOutdatedProblem(of: id)
            } while self.changedWhileRefreshing.contains(id)
        }
        self.refreshes[id] = refresh
        await refresh.value
    }

    /// Clears the problem of a failed push or release once its commits reached GitHub some other way, or are gone.
    private func dropOutdatedProblem(of id: Project.ID) {
        guard
            let action: Action = self.failedActions[id],
            let snapshot: ProjectSnapshot = self.projects.first(where: { $0.id == id })?.snapshot else
        {
            return
        }

        let isOutdated: Bool = switch action {
            case .prepareRelease:
                false

            case let .push(commits, _):
                !snapshot.waiting.contains(commits[0])

            case let .release(environments):
                if case let .used(current) = snapshot.environments {
                    !current.unreleased.contains(environments.stagingCommit)
                } else {
                    true
                }
        }
        if isOutdated {
            self.failedActions[id] = nil
            self.update(id) { $0.problem = nil }
        }
    }

    /// Throws only when cancelled, because that says nothing about the repository.
    private nonisolated static func load(_ repository: GitRepository) async throws -> Project.State {
        do {
            return try await .loaded(repository.snapshot())
        } catch let error as CancellationError {
            throw error
        } catch {
            let name: String = repository.directory.lastPathComponent
            Logger(subsystem: "com.adamekka.Unpushed", category: "projects")
                .error("Reading \(name, privacy: .public) failed: \(String(describing: error), privacy: .public)")
            return .unreadable(Problem(title: "Could not read \(name)", error: error))
        }
    }

    private func fetch() async {
        guard case .ready = self.phase else {
            return
        }

        if case .fetching = self.fetchState {
            return
        }

        self.fetchState = .fetching
        var problems: [Problem] = []
        repeat {
            if self.isFullFetchRequested {
                self.isFullFetchRequested = false
                self.pausedFetches = [:]
            }
            problems = []
            let due: [Project] = self.projects.filter { self.pausedFetches[$0.id] == nil }
            let failures: [(Project, any Error)?]? = try? await due.concurrentMap(limit: 6) { project in
                do {
                    // The file watcher sees the fetched commits and refreshes the project.
                    try await project.repository.fetch()
                    return nil
                } catch {
                    return (project, error)
                }
            }
            guard !Task.isCancelled else {
                self.fetchState = .notFetched
                return
            }

            for case let (project, error)? in failures ?? [] {
                self.logger.error(
                    "Fetching \(project.name, privacy: .public) failed: \(String(describing: error), privacy: .public)",
                )
                let problem: Problem = .init(title: "Could not check \(project.name) on GitHub", error: error)
                if (error as? GitFailure)?.isPermanent == true {
                    self.pausedFetches[project.id] = problem
                } else {
                    problems.append(problem)
                }
            }
        } while self.isFullFetchRequested
        problems += self.pausedFetches.values
        self.fetchState = problems.isEmpty ? .fetched(.now) : .failed(problems.sorted { $0.title < $1.title })
    }

    private func update(_ id: Project.ID, _ change: (inout Project) -> Void) {
        // A project can disappear while Git works on it.
        guard let index: Int = self.projects.firstIndex(where: { $0.id == id }) else {
            return
        }

        change(&self.projects[index])
    }

    // MARK: - Actions

    private enum Action {
        case prepareRelease
        /// Commits newest first, at least one.
        case push([Commit], ProjectSnapshot.LocalBranch)
        case release(Environments.Pair)
    }

    /// Pushes the commits that are on screen.
    func push(_ project: Project, _ snapshot: ProjectSnapshot) {
        guard case let .ready(branch) = snapshot.pushState, !snapshot.waiting.isEmpty else {
            assertionFailure("Push is only offered for a branch with unpushed commits.")
            return
        }

        self.perform(.push(snapshot.waiting, branch), on: project)
    }

    /// Reads staging and prod from GitHub again, then asks for confirmation.
    func prepareRelease(of project: Project) {
        // A second confirmation would replace the one on screen just before it is clicked.
        guard !self.isPreparingRelease, self.releaseCandidate == nil else {
            return
        }

        self.isPreparingRelease = true
        self.perform(.prepareRelease, on: project)
    }

    func release(_ candidate: ReleaseCandidate) {
        guard let project: Project = self.projects.first(where: { $0.id == candidate.projectID }) else {
            return
        }

        self.perform(.release(candidate.environments), on: project)
    }

    func stop(_ project: Project) {
        self.actions[project.id]?.cancel()
    }

    func openInT3Code(_ project: Project) {
        Task {
            do {
                try await T3Code.open(project.id, environment: self.loginEnvironment)
            } catch {
                self.logger.error("Opening T3 Code failed: \(String(describing: error), privacy: .public)")
                self.t3CodeProblem = Problem(title: "Could not open T3 Code", error: error)
            }
        }
    }

    func dismissProblem(of project: Project) {
        self.update(project.id) { $0.problem = nil }
        self.failedActions[project.id] = nil
    }

    private func perform(_ action: Action, on project: Project) {
        guard self.actions[project.id] == nil else {
            assertionFailure("A busy project offers Stop instead of other actions.")
            return
        }

        self.update(project.id) {
            $0.activity = switch action {
                case .prepareRelease:
                    .preparingRelease

                case .push:
                    .pushing

                case .release:
                    .releasing
            }
            $0.problem = nil
        }
        self.failedActions[project.id] = nil

        let run: PushRun? = switch action {
            case .prepareRelease:
                nil

            case let .push(commits, branch):
                PushRun(projectID: project.id, commitCount: commits.count, destination: .branch(branch.name))

            case let .release(environments):
                PushRun(projectID: project.id, commitCount: environments.unreleased.count, destination: .prod)
        }
        if let run {
            self.pushRuns[project.id] = run
            self.selection = .push(run)
        }

        let repository: GitRepository = project.repository
        let running: Task<ReleaseCandidate?, any Error> = .init {
            if let run {
                await self.expectChecks(of: repository, in: run)
            }
            let onOutput: @Sendable (Data) async -> Void = { await run?.append($0) }
            switch action {
                case .prepareRelease:
                    return try await self.readReleaseCandidate(of: project)

                case let .push(commits, branch):
                    try await repository.push(commits[0], of: branch, onOutput: onOutput)
                    return nil

                case let .release(environments):
                    try await repository.release(environments, onOutput: onOutput)
                    return nil
            }
        }
        self.actions[project.id] = running

        // Stop cancels only the task above. What follows always runs, so the list shows what really happened.
        Task {
            let result: Result<ReleaseCandidate?, any Error> = await running.result
            self.update(project.id) { $0.activity = .finishing }
            var candidate: ReleaseCandidate? = nil
            var problem: Problem? = nil
            switch result {
                case let .failure(error):
                    if error is CancellationError {
                        self.logger.notice("Stopped an action on \(project.name, privacy: .public)")
                    } else {
                        self.logger.error(
                            "An action on \(project.name, privacy: .public) failed: \(String(describing: error), privacy: .public)",
                        )
                    }
                    let outcome: PushRun.State
                    (outcome, problem) = await self.outcome(after: error, of: action, on: project)
                    run?.finish(outcome)

                case let .success(value):
                    candidate = value
                    run?.finish(.succeeded)
            }
            await self.refresh(project.id)

            self.actions[project.id] = nil
            self.update(project.id) {
                $0.activity = .idle
                $0.problem = problem
            }
            if case .prepareRelease = action {
                self.isPreparingRelease = false
                self.releaseCandidate = candidate
            }
        }
    }

    /// Lists the checks before the first one prints anything.
    private func expectChecks(of repository: GitRepository, in run: PushRun) async {
        do {
            try await run.expect(checks: repository.prePushChecks())
        } catch is CancellationError {
            // Stopped before the push started, which the push itself notices.
        } catch {
            // Git runs the checks either way, and the log still shows them.
            self.logger.error("Listing checks failed: \(String(describing: error), privacy: .public)")
        }
    }

    /// Returns `nil` when there is nothing to release anymore. The refreshed project then explains why.
    private func readReleaseCandidate(of project: Project) async throws -> ReleaseCandidate? {
        try await project.repository.fetch()
        let snapshot: ProjectSnapshot = try await project.repository.snapshot()
        guard case let .used(environments) = snapshot.environments, environments.state == .ready else {
            return nil
        }

        return ReleaseCandidate(
            projectID: project.id,
            projectName: project.name,
            environments: environments,
            libraryPins: snapshot.libraryPins[environments.stagingCommit.id] ?? [],
        )
    }

    /// Explains a failed action. GitHub can accept a push that was stopped or lost its connection right after, so this
    /// asks it before claiming that nothing changed.
    private func outcome(
        after failure: any Error,
        of action: Action,
        on project: Project,
    )
        async -> (state: PushRun.State, problem: Problem?)
    {
        func failed(_ problem: Problem) -> (PushRun.State, Problem?) {
            (.failed(problem), problem)
        }

        let commit: Commit
        let branch: String
        let title: String
        switch action {
            case .prepareRelease:
                return failure is CancellationError
                    ? (.stopped, nil)
                    : failed(Problem(title: "Could not check \(project.name) on GitHub", error: failure))

            case let .push(commits, localBranch):
                commit = commits[0]
                branch = localBranch.name
                title = "Could not push \(project.name)"

            case let .release(environments):
                commit = environments.stagingCommit
                branch = GitRepository.prodBranch
                title = "Could not release \(project.name)"
        }

        // When nothing was sent, commits that are on GitHub anyway got there some other way.
        let isNothingSent: Bool = switch failure {
            case is GitRepository.ChangedMeanwhile, is GitRepository.ProdChangedMeanwhile:
                true

            case let failure as GitFailure:
                // A release fetches before it pushes, and Git does not push after a failed check. Settings can come
                // before the word, and a push never contains it, because branch names have no spaces.
                failure.command.contains(" fetch ")
                    || self.pushRuns[project.id]?.checks.contains { $0.state == .failed } == true

            default:
                false
        }
        do {
            let isSent: Bool = if isNothingSent {
                false
            } else {
                try await project.repository.isOnGitHub(commit, branch: branch)
            }
            guard isSent else {
                self.failedActions[project.id] = action
                return failure is CancellationError
                    ? (.stopped, nil)
                    : failed(Problem(title: title, error: failure))
            }
        } catch {
            self.failedActions[project.id] = action
            // A push that fails without a connection is ordinary. Anything else could have changed GitHub.
            if case .push = action, !(failure is CancellationError) {
                return failed(Problem(title: title, error: failure))
            }
            let problem: Problem = .init(
                title: "Could not check whether \(project.name) reached \(branch) on GitHub",
                error: error,
            )
            // The page of the push shows its log, which ended before this check.
            self.pushRuns[project.id]?.append(Data("\n\(problem.details)\n".utf8))
            return failed(problem)
        }

        // The commits are where the user sent them. Only a release they tried to stop needs a word.
        if case .release = action, failure is CancellationError {
            return (.succeeded, Problem(
                title: "\(project.name) was released before it could be stopped",
                details: "Prod on GitHub already had the commits when you pressed Stop.",
            ))
        }
        return (.succeeded, nil)
    }

    // MARK: - Tests

    #if DEBUG
        /// Reads clones from a temporary directory, so tests never touch the real repositories.
        init(testing codeDirectory: URL, loginEnvironment: @escaping () async throws -> [String: String]) {
            self.codeDirectory = codeDirectory
            self.readLoginEnvironment = loginEnvironment
        }

        /// The check that otherwise runs every few minutes.
        func fetchForTesting() async {
            await self.fetch()
        }
    #endif
}
