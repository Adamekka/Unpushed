//
//  ProjectStore.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import AppKit
import ObservableUserDefault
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
    private static let threadInterval: Duration = .seconds(60)

    private(set) var phase: Phase = .starting
    private(set) var projects: [Project] = []
    private(set) var fetchState: FetchState = .notFetched
    var selection: ListSelection? = .environments
    /// The last push or release of each project since the app started.
    private(set) var pushRuns: [Project.ID: PushRun] = [:]
    private(set) var isPreparingRelease: Bool = false
    var releaseCandidate: ReleaseCandidate? = nil
    var t3CodeProblem: Problem? = nil

    @ObservableUserDefault(.init(key: "disabledProjects", defaultValue: [], store: .standard))
    @ObservationIgnored private var disabledAddresses: [String]
    @ObservationIgnored private let codeDirectory: URL
    @ObservationIgnored private let readLoginEnvironment: () async throws -> [String: String]
    @ObservationIgnored private let readThreads: ([Commit], [String: String]) async throws
        -> [Commit: [T3Thread]]
    @ObservationIgnored private let logger: Logger = .init(subsystem: "com.adamekka.Unpushed", category: "projects")
    @ObservationIgnored private var loginEnvironment: [String: String] = [:]
    /// What T3 Code last said about each commit since the app started. It stays when a project has nothing unpushed for
    /// a while or T3 Code does not answer once.
    @ObservationIgnored private var lastKnownThreads: [Commit: [T3Thread]] = [:]
    @ObservationIgnored private var unrelatedClones: Set<URL> = []
    @ObservationIgnored private var watcher: RepositoryWatcher? = nil
    @ObservationIgnored private var refreshes: [Project.ID: Task<Void, Never>] = [:]
    @ObservationIgnored private var changedWhileRefreshing: Set<Project.ID> = []
    @ObservationIgnored private var actions: [Project.ID: Task<ReleaseCandidate?, any Error>] = [:]
    /// The action behind each project's problem.
    @ObservationIgnored private var failedActions: [Project.ID: (action: Action, error: any Error)] = [:]
    /// Projects whose last fetch failed in a way that waiting does not fix. Only a manual refresh tries them again.
    @ObservationIgnored private var pausedFetches: [Project.ID: Problem] = [:]
    /// Set by a manual refresh, which includes the paused projects.
    @ObservationIgnored private var isFullFetchRequested: Bool = false
    @ObservationIgnored private var lastFullRefresh: ContinuousClock.Instant? = nil

    init() {
        self.codeDirectory = Organization.codeDirectory
        self.readLoginEnvironment = LoginShell.environment
        self.readThreads = T3Code.threads(thatMade:environment:)
    }

    // MARK: - Lists

    /// Unpushed commits that are ready to be read and pushed, the most recently changed project first.
    var waiting: [UnpushedWork] {
        self.projects
            .compactMap(\.finishedWork)
            .sorted { $0.commits[0].date > $1.commits[0].date }
    }

    /// Unpushed commits agents are still working on, the most recently changed project first.
    var inProgress: [UnpushedWork] {
        self.projects
            .compactMap(\.workInProgress)
            .sorted { $0.commits[0].date > $1.commits[0].date }
    }

    /// Projects that lack commits from GitHub and have no finished work. The others are in the waiting list.
    var behind: [(project: Project, snapshot: ProjectSnapshot)] {
        self.loaded
            .filter { project, snapshot in
                !snapshot.incoming.isEmpty && project.finishedWork == nil && !project.isReadingThreads
            }
            .sorted { $0.project.name.localizedStandardCompare($1.project.name) == .orderedAscending }
    }

    /// Projects whose push or failed pull is in no other list, because none of their work is waiting anymore. A thread
    /// can continue during a push, and a pull that could not be undone leaves no branch checked out.
    var unlistedActions: [Project] {
        self.projects.filter { project in
            guard
                project.finishedWork == nil,
                // The list of projects behind GitHub shows them as well.
                project.snapshot?.incoming.isEmpty == true else
            {
                return false
            }

            if project.problem != nil, case .pull? = self.failedActions[project.id]?.action {
                return true
            }
            guard
                let run: PushRun = self.pushRuns[project.id],
                // The page of staging and prod leads back to releases.
                case .branch = run.destination else
            {
                return false
            }

            return switch run.state {
                case let .failed(problem):
                    // The project gets the problem a moment later.
                    project.problem == problem || project.activity == .finishing

                case .running:
                    true

                case .stopped, .succeeded:
                    false
            }
        }
    }

    /// Whether some unpushed commits are not listed yet.
    var isReadingThreads: Bool {
        self.projects.contains(where: \.isReadingThreads)
    }

    /// Why finished work cannot be told from unfinished. All projects ask the same T3 Code, so one reason is enough.
    var threadsProblem: Problem? {
        let unread: [Project] = self.projects.filter { $0.threads.problem != nil }
        guard let problem: Problem = unread.first?.threads.problem else {
            return nil
        }

        let isUnfinishedWorkListed: Bool = unread.contains { project in
            project.finishedWork?.commits.contains { project.threads.byCommit[$0] == nil } == true
        }
        return Problem(
            title: isUnfinishedWorkListed
                ? "\(problem.title), so unfinished work is listed too"
                : "\(problem.title), so thread statuses can be out of date",
            details: problem.details,
            reason: problem.reason,
        )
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

    /// Projects the user turned off. The app does not read, fetch or list them.
    private(set) var disabled: Set<Project.ID> {
        get { Set(self.disabledAddresses.compactMap(URL.init(string:))) }
        set { self.disabledAddresses = newValue.map(\.absoluteString).sorted() }
    }

    // MARK: - Loading

    /// Loads everything, then keeps checking GitHub and T3 Code until the task is cancelled.
    func run() async {
        await self.start()
        async let threads: Void = self.keepReadingThreads()
        while await (try? Task.sleep(for: Self.fetchInterval)) != nil {
            await self.fetch()
        }
        await threads
    }

    /// T3 Code does not tell when an agent finishes.
    private func keepReadingThreads() async {
        while await (try? Task.sleep(for: Self.threadInterval)) != nil {
            // T3 Code works a third of a second for each project. A hidden window catches up when it is activated.
            if NSApplication.shared.occlusionState.contains(.visible) {
                await self.refreshUnpushed()
            }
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

        async let threads: Void = self.readNewThreads()
        await self.fetch()
        await threads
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
            // The user often comes from T3 Code, where a thread has just finished.
            await self.refreshUnpushed()
            return
        }

        await self.discoverAndRefresh(skipping: self.knownClones)
    }

    private var knownClones: Set<URL> {
        self.unrelatedClones.union(self.projects.map(\.id))
    }

    func setEnabled(_ isEnabled: Bool, _ project: Project.ID) {
        if isEnabled {
            self.disabled.remove(project)
        } else {
            self.disabled.insert(project)
        }
        Task {
            await self.discoverAndRefresh(skipping: self.knownClones)
            // Checks a project that was turned on, and forgets why one that was turned off could not be checked.
            self.isFullFetchRequested = true
            await self.fetch()
        }
    }

    private func discoverAndRefresh(skipping known: Set<URL>) async {
        do {
            let existing: Set<Project.ID> = .init(self.projects.map(\.id))
            try await self.discover(skipping: known)
            await self.refresh(existing)
            await self.readNewThreads()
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
        // Another discovery can add a project that is turned on while this one runs.
        let skipped: Set<URL> = known.union(self.disabled)
        let discovery: GitRepository.Discovery = try await GitRepository.find(
            in: self.codeDirectory,
            skipping: skipped,
            git: Git(loginEnvironment: self.loginEnvironment),
        )
        let names: [URL: String] = .init(
            uniqueKeysWithValues: discovery.repositories.map { ($0.directory, $0.name) },
        )

        func isCurrent(_ project: Project) -> Bool {
            if self.disabled.contains(project.id) {
                false
            } else if skipped.contains(project.id) {
                FileManager.default.fileExists(atPath: project.id.appending(path: ".git").path(percentEncoded: false))
            } else {
                names[project.id] == project.repository.name
            }
        }

        let currentIDs: Set<Project.ID> = .init(self.projects.filter(isCurrent).map(\.id))
        let added: [Project] = try await discovery.repositories
            .filter { !currentIDs.contains($0.directory) }
            .concurrentMap(limit: 6) { repository in
                let state: Project.State = try await Self.readState(of: repository)
                let isPushed: Bool = switch state {
                    case let .loaded(snapshot):
                        snapshot.waiting.isEmpty

                    case .unreadable:
                        true
                }
                // Finding the threads can take many seconds, and the other lists do not have to wait for them.
                return Project(repository: repository, state: state, threads: isPushed ? .known([:]) : .reading)
            }

        // Another discovery can have finished while this one loaded.
        let before: Set<Project.ID> = .init(self.projects.map(\.id))
        self.projects.removeAll { !isCurrent($0) }
        let kept: Set<Project.ID> = .init(self.projects.map(\.id))
        self.projects += added.filter { !kept.contains($0.id) && !self.disabled.contains($0.id) }
        self.unrelatedClones = self.unrelatedClones.intersection(known).union(discovery.unrelated)

        let after: Set<Project.ID> = .init(self.projects.map(\.id))
        self.pausedFetches = self.pausedFetches.filter { after.contains($0.key) }
        if self.watcher == nil || before != after {
            // Without this, the next attempt would keep the old one, which does not know the new clones.
            self.watcher = nil
            self.watcher = try RepositoryWatcher(directories: Array(after), since: start) { [weak self] changed in
                Task {
                    await self?.refresh(changed)
                }
            }
        }
    }

    /// Completes the projects that `discover` just added.
    private func readNewThreads() async {
        await self.refresh(Set(self.projects.filter(\.isReadingThreads).map(\.id)))
    }

    /// Reads the projects again whose lists depend on their threads.
    private func refreshUnpushed() async {
        await self.refresh(Set(self.loaded.filter { !$0.snapshot.waiting.isEmpty }.map(\.project.id)))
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
                    let (state, threads): (Project.State, Project.Threads) = try? await self.load(repository) else
                {
                    return
                }

                self.update(id) {
                    $0.state = state
                    $0.threads = threads
                }
                // After a change in the meantime, this state can be older than the problem. The next round reads the
                // project again.
                if !self.changedWhileRefreshing.contains(id) {
                    self.dropOutdatedProblem(of: id)
                }
            } while self.changedWhileRefreshing.contains(id)
        }
        self.refreshes[id] = refresh
        await refresh.value
    }

    /// Clears the problem of a failed action once someone did the same some other way, or its commits are gone.
    private func dropOutdatedProblem(of id: Project.ID) {
        guard
            let (action, error): (Action, any Error) = self.failedActions[id],
            let snapshot: ProjectSnapshot = self.projects.first(where: { $0.id == id })?.snapshot else
        {
            return
        }

        let isOutdated: Bool = switch action {
            case .prepareRelease:
                false

            case .pull:
                // A rebase checks out no branch until it ends, and then nothing counts as missing.
                snapshot.checkout != .detached
                    && (snapshot.incoming.isEmpty || error is GitRepository.UnfinishedRebase)

            case let .push(work, _):
                !snapshot.waiting.contains(work.commits[0])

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

    /// Reads the commits and the threads together, so work in progress never shows up as finished in between. Throws
    /// only when cancelled, because that says nothing about the project.
    private func load(_ repository: GitRepository) async throws -> (Project.State, Project.Threads) {
        let state: Project.State = try await Self.readState(of: repository)
        guard case let .loaded(snapshot) = state, !snapshot.waiting.isEmpty else {
            return (state, .known([:]))
        }

        return try await (state, self.threads(thatMade: snapshot.waiting))
    }

    /// Throws only when cancelled.
    private func threads(thatMade commits: [Commit]) async throws -> Project.Threads {
        do {
            let threads: [Commit: [T3Thread]] = try await self.readThreads(commits, self.loginEnvironment)
            self.lastKnownThreads.merge(threads) { _, new in new }
            return .known(threads)
        } catch let error as CancellationError {
            throw error
        } catch let error as T3Code.NotRunning {
            // Without T3 Code no agent works, so nothing changes until it opens again.
            return .unknown(
                Problem(title: "T3 Code is closed", error: error),
                lastKnown: commits.reduce(into: [:]) { $0[$1] = self.lastKnownThreads[$1] },
            )
        } catch {
            self.logger.error("Reading threads failed: \(String(describing: error), privacy: .public)")
            return .unknown(Problem(title: "Could not read T3 threads", error: error), lastKnown: [:])
        }
    }

    /// Finds the threads that made the commits of branches, and keeps them current until the task is cancelled.
    ///
    /// Only the lists on screen ask for this, because T3 Code works a third of a second for each project.
    func keepReadingThreads(ofBranchesWith commits: [Commit], update: (Project.Threads) -> Void) async {
        func read() async {
            if let threads: Project.Threads = try? await self.threads(thatMade: commits) {
                update(threads)
            }
        }

        await read()
        while await (try? Task.sleep(for: Self.threadInterval)) != nil {
            if NSApplication.shared.occlusionState.contains(.visible) {
                await read()
            }
        }
    }

    private nonisolated static func readState(of repository: GitRepository) async throws -> Project.State {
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

            for case let (project, error)? in failures ?? [] where !self.disabled.contains(project.id) {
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

        var project: Project = self.projects[index]
        change(&project)
        // Every change makes SwiftUI build all lists again, and most of the time a project was read for nothing.
        if project != self.projects[index] {
            self.projects[index] = project
        }
    }

    // MARK: - Actions

    private enum Action {
        case prepareRelease
        case pull(Commit, ProjectSnapshot.LocalBranch, head: Commit.ID?)
        case push(UnpushedWork, ProjectSnapshot.LocalBranch)
        case release(Environments.Pair)
    }

    /// Gets the commits from GitHub that are on screen and puts the unpushed ones on top of them.
    func pull(_ project: Project) {
        guard
            let snapshot: ProjectSnapshot = project.snapshot,
            case let .behind(branch) = snapshot.pushState,
            let newest: Commit = snapshot.incoming.first,
            project.workInProgress == nil else
        {
            assertionFailure("Pull is only offered for a branch behind GitHub that no agent is working on.")
            return
        }

        self.perform(.pull(newest, branch, head: snapshot.headID), on: project)
    }

    /// Pushes the commits that are on screen.
    func push(_ work: UnpushedWork) {
        guard case let .ready(branch) = work.snapshot.pushState else {
            assertionFailure("Push is only offered for a branch that can be pushed.")
            return
        }

        self.perform(.push(work, branch), on: work.project)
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

    /// Finds the threads of a commit that is not in the lists of unpushed work.
    func threads(thatMade commit: Commit) async throws -> [T3Thread] {
        try await self.readThreads([commit], self.loginEnvironment)[commit] ?? []
    }

    /// Opens an empty thread in the project.
    func openInT3Code(_ project: Project) {
        self.openT3Code { try await T3Code.open(project.id, environment: self.loginEnvironment) }
    }

    func openInT3Code(_ thread: T3Thread) {
        self.openT3Code { try await T3Code.open(thread) }
    }

    private func openT3Code(_ open: @escaping () async throws -> Void) {
        Task {
            do {
                try await open()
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

                case .pull:
                    .pulling

                case .push:
                    .pushing

                case .release:
                    .releasing
            }
            $0.problem = nil
        }
        self.failedActions[project.id] = nil

        let run: PushRun? = switch action {
            case .prepareRelease, .pull:
                nil

            case let .push(work, branch):
                PushRun(
                    projectID: project.id,
                    commits: work.commits,
                    unpushed: work.snapshot.waiting,
                    destination: .branch(branch.name),
                    threads: work.threads,
                )

            case let .release(environments):
                PushRun(
                    projectID: project.id,
                    commits: environments.unreleased,
                    unpushed: environments.unreleased,
                    destination: .prod,
                    threads: [],
                )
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

                case let .pull(commit, branch, head):
                    try await repository.pull(commit, of: branch, head: head)
                    return nil

                case let .push(work, branch):
                    try await repository.push(work.commits[0], of: branch, onOutput: onOutput)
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
            if case .pull = action, self.failedActions[project.id] == nil {
                // Someone else pulled in the meantime, so there is nothing left to explain.
                problem = nil
            }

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

            case .pull:
                guard !(failure is CancellationError) else {
                    return (.stopped, nil)
                }

                self.failedActions[project.id] = (action, failure)
                return failed(Problem(title: "Could not pull \(project.name)", error: failure))

            case let .push(work, localBranch):
                commit = work.commits[0]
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
                self.failedActions[project.id] = (action, failure)
                return failure is CancellationError
                    ? (.stopped, nil)
                    : failed(Problem(title: title, error: failure))
            }
        } catch {
            self.failedActions[project.id] = (action, failure)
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
        init(
            testing codeDirectory: URL,
            loginEnvironment: @escaping () async throws -> [String: String],
            threads: @escaping ([Commit]) async throws -> [Commit: [T3Thread]],
        ) {
            self.codeDirectory = codeDirectory
            self.readLoginEnvironment = loginEnvironment
            self.readThreads = { commits, _ in try await threads(commits) }
        }

        /// The check that otherwise runs every few minutes.
        func fetchForTesting() async {
            await self.fetch()
        }
    #endif
}
