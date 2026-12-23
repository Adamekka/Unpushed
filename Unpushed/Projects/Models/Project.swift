//
//  Project.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation

nonisolated struct Project: Identifiable {
    enum Activity {
        /// Reads the result of an action. There is nothing left to stop.
        case finishing
        case idle
        case preparingRelease
        case pulling
        case pushing
        case releasing
    }

    enum State {
        case loaded(ProjectSnapshot)
        case unreadable(Problem)
    }

    enum Threads {
        /// The threads that made each commit. A commit no agent made has none.
        case known([Commit.ID: [T3Thread]])
        case reading
        case unknown(Problem)

        var problem: Problem? {
            switch self {
                case .known, .reading:
                    nil

                case let .unknown(problem):
                    problem
            }
        }

        /// The threads that made `commits`, in the order of the commits. Empty when they are not known.
        func makers(of commits: [Commit]) -> [T3Thread] {
            switch self {
                case let .known(threads):
                    commits.flatMap { threads[$0.id] ?? [] }.uniqued

                case .reading, .unknown:
                    []
            }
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

    /// The unpushed commits no agent is working on. That is all of them when the threads are unknown.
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

    /// `select` gets the parts, newest first, and the index of the first one that is finished with everything below it.
    private func work(select: ([UnpushedWork.Part], Int) -> ArraySlice<UnpushedWork.Part>) -> UnpushedWork? {
        guard let snapshot: ProjectSnapshot = self.snapshot else {
            return nil
        }

        let threads: [Commit.ID: [T3Thread]]
        switch self.threads {
            case let .known(known):
                threads = known

            case .reading:
                return nil

            case .unknown:
                threads = [:]
        }
        var parts: [UnpushedWork.Part] = []
        for commit in snapshot.waiting {
            let makers: [T3Thread] = threads[commit.id] ?? []
            if let last: UnpushedWork.Part = parts.last, last.threads == makers {
                parts[parts.count - 1] = .init(threads: makers, commits: last.commits + [commit])
            } else {
                parts.append(.init(threads: makers, commits: [commit]))
            }
        }

        // Pushing a commit also pushes everything below it.
        let lastUnfinished: Int? = parts.lastIndex { !$0.threads.allSatisfy(\.isFinished) }
        let selected: ArraySlice<UnpushedWork.Part> = select(parts, lastUnfinished.map { $0 + 1 } ?? 0)
        return selected.isEmpty ? nil : UnpushedWork(project: self, snapshot: snapshot, parts: Array(selected))
    }
}
