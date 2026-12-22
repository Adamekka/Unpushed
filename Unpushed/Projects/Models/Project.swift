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
        case pushing
        case releasing
    }

    enum State {
        case loaded(ProjectSnapshot)
        case unreadable(Problem)
    }

    let repository: GitRepository
    var state: State
    var activity: Activity = .idle
    /// Why the last push or release failed.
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
}
