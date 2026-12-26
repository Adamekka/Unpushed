//
//  Project.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation

nonisolated struct Project: Equatable, Identifiable {
    enum Activity {
        /// Reads the result of an action. There is nothing left to stop.
        case finishing
        case idle
        case preparingRelease
        case pulling
        case pushing
        case releasing
    }

    enum State: Equatable {
        case loaded(ProjectSnapshot)
        case unreadable(Problem)
    }

    enum Threads: Equatable {
        /// The threads that made each commit. A commit no agent made has none.
        case known([Commit.ID: [T3Thread]])
        case reading
        /// `lastKnown` has the threads from before T3 Code was closed. It is empty when reading failed for another
        /// reason, because then the threads can have finished since.
        case unknown(Problem, lastKnown: [Commit.ID: [T3Thread]])

        var problem: Problem? {
            switch self {
                case .known, .reading:
                    nil

                case let .unknown(problem, _):
                    problem
            }
        }

        /// The threads that made each commit, as far as they are known.
        var byCommit: [Commit.ID: [T3Thread]] {
            switch self {
                case let .known(threads), let .unknown(_, threads):
                    threads

                case .reading:
                    [:]
            }
        }

        /// The threads that made `commits`, in the order of the commits. Empty when they are not known.
        func makers(of commits: [Commit]) -> [T3Thread] {
            commits.flatMap { self.byCommit[$0.id] ?? [] }.uniqued
        }
    }

    let repository: GitRepository
    var state: State
    var threads: Threads
    var activity: Activity = .idle
    /// Why the last pull, push or release failed.
    var problem: Problem? = nil

    var id: URL {
        self.repository.directory
    }

    var name: String {
        self.repository.directory.lastPathComponent
    }

    var snapshot: ProjectSnapshot? {
        switch self.state {
            case let .loaded(snapshot):
                snapshot

            case .unreadable:
                nil
        }
    }

    var isReadingThreads: Bool {
        switch self.threads {
            case .known, .unknown:
                false

            case .reading:
                true
        }
    }

    /// The unpushed commits no agent is working on. A commit whose threads are unknown counts as one of them.
    var finishedWork: UnpushedWork? {
        self.work { $0[$1...] }
    }

    /// The unpushed commits of unfinished threads, and the ones on top of them.
    var workInProgress: UnpushedWork? {
        self.work { $0[..<$1] }
    }

    /// The threads that made the unpushed commits, the one with the newest commit first.
    var unpushedThreads: [T3Thread] {
        [self.workInProgress, self.finishedWork].compactMap(\.self).flatMap(\.threads).uniqued
    }

    /// What pushing `commit` sends, which is also everything below it. `nil` while an agent is working on any of that.
    func pushableWork(from commit: Commit) -> UnpushedWork? {
        guard
            let snapshot: ProjectSnapshot = self.snapshot, !self.isReadingThreads,
            let index: Int = snapshot.waiting.firstIndex(of: commit) else
        {
            return nil
        }

        let parts: [UnpushedWork.Part] = self.parts(of: snapshot.waiting[index...])
        return parts.flatMap(\.threads).contains(where: \.isWorking)
            ? nil
            : UnpushedWork(project: self, snapshot: snapshot, parts: parts)
    }

    /// The newest commit that can be pushed and is not one of `known`.
    func newestPushableCommit(besides known: [Commit]) -> Commit? {
        self.snapshot?.waiting.first { !known.contains($0) && self.pushableWork(from: $0) != nil }
    }

    /// `select` gets the parts, newest first, and the index of the first one that is finished with everything below it.
    private func work(select: ([UnpushedWork.Part], Int) -> ArraySlice<UnpushedWork.Part>) -> UnpushedWork? {
        guard let snapshot: ProjectSnapshot = self.snapshot, !self.isReadingThreads else {
            return nil
        }

        let parts: [UnpushedWork.Part] = self.parts(of: snapshot.waiting[...])
        // Pushing a commit also pushes everything below it.
        let lastUnfinished: Int? = parts.lastIndex { !$0.threads.allSatisfy(\.isFinished) }
        let selected: ArraySlice<UnpushedWork.Part> = select(parts, lastUnfinished.map { $0 + 1 } ?? 0)
        return selected.isEmpty ? nil : UnpushedWork(project: self, snapshot: snapshot, parts: Array(selected))
    }

    private func parts(of commits: ArraySlice<Commit>) -> [UnpushedWork.Part] {
        let threads: [Commit.ID: [T3Thread]] = self.threads.byCommit
        var groups: [(threads: [T3Thread], commits: [Commit])] = []
        for commit in commits {
            let makers: [T3Thread] = threads[commit.id] ?? []
            if groups.last?.threads == makers {
                groups[groups.count - 1].commits.append(commit)
            } else {
                groups.append((makers, [commit]))
            }
        }
        return groups.map(UnpushedWork.Part.init)
    }
}
