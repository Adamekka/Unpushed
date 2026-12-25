//
//  OtherBranch.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation

/// Unpushed work outside the checked-out branch and missing from it, such as an agent's worktree.
nonisolated struct OtherBranch: Equatable, Identifiable {
    enum Location: Hashable {
        case branch(String)
        /// A worktree with no branch checked out.
        case detachedWorktree(URL)
    }

    let location: Location
    /// The newest commit of the branch, even when only older ones are listed.
    let tipID: Commit.ID
    /// Newest first. A commit on several branches is listed on one of them.
    let commits: [Commit]

    var id: Location {
        self.location
    }

    var name: String {
        switch self.location {
            case let .branch(name):
                name

            case let .detachedWorktree(directory):
                directory.lastPathComponent
        }
    }
}
