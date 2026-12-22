//
//  TrackedLibraryBranch.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation

/// A library branch with the projects that depend on it.
nonisolated struct TrackedLibraryBranch: Identifiable {
    struct User: Hashable, Identifiable {
        let projectName: String
        let branchName: String

        var id: Self {
            self
        }
    }

    enum Stage {
        /// The projects can go back to the library's main branch.
        case merged
        /// The branch was deleted or is not fetched yet, so nothing shows whether its changes are on main.
        case notFound
        case onlyOnThisMac(LibraryBranch)
        case published(LibraryBranch)
    }

    let pin: LibraryPin
    let project: Project
    /// `nil` when neither this Mac nor GitHub has the branch.
    let branch: LibraryBranch?
    let users: [User]

    var id: LibraryPin {
        self.pin
    }

    /// Merged and missing branches count as the newest, because their projects can be updated right away.
    var newestDate: Date {
        self.branch?.commits.first?.date ?? .distantFuture
    }

    var stage: Stage {
        guard let branch: LibraryBranch = self.branch else {
            return .notFound
        }

        return if branch.commits.isEmpty {
            .merged
        } else if branch.unpushedCount > 0 {
            .onlyOnThisMac(branch)
        } else {
            .published(branch)
        }
    }
}
