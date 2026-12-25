//
//  ProjectSnapshot.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

/// Everything the app shows about one repository, read at one moment.
nonisolated struct ProjectSnapshot: Equatable {
    enum Checkout: Equatable {
        case branch(LocalBranch)
        case detached
    }

    /// A branch on this Mac. A push updates the branch with the same name on GitHub and never the one it was created
    /// from, even though Git often records that one as its upstream.
    struct LocalBranch: Equatable {
        let name: String
        /// Whether the branch tracks the one with the same name on GitHub.
        let isUpstreamSet: Bool
    }

    enum PushState: Equatable {
        /// GitHub has commits the branch lacks.
        case behind(LocalBranch)
        case noBranch
        case ready(LocalBranch)
        /// Prod only changes through a confirmed release.
        case releaseOnly
    }

    let checkout: Checkout
    /// `nil` in a repository without commits.
    let headID: Commit.ID?
    /// Commits on the checked-out branch that are not on GitHub, newest first.
    let waiting: [Commit]
    /// Commits on GitHub that the checked-out branch does not have yet, newest first.
    let incoming: [Commit]
    let uncommittedCount: Int
    let otherBranches: [OtherBranch]
    let environments: Environments
    /// Recent commits of the checked-out branch that are on GitHub, newest first.
    let settled: [Commit]
    /// Libraries used from another branch than main, by the commit that uses them: the checked-out one, staging on
    /// GitHub, and the newest of each other branch.
    let libraryPins: [Commit.ID: [LibraryPin]]
    /// All branches except main, when this repository is a library.
    let libraryBranches: [LibraryBranch]

    /// The newest commit of the checked-out branch and of every other branch with local work.
    var branchTips: [(branchName: String, commit: Commit.ID)] {
        let current: [(String, Commit.ID)] = switch self.checkout {
            case let .branch(branch):
                self.headID.map { [(branch.name, $0)] } ?? []

            case .detached:
                []
        }
        return current + self.otherBranches.map { ($0.name, $0.tipID) }
    }

    var pushState: PushState {
        switch self.checkout {
            case let .branch(branch):
                if !self.incoming.isEmpty {
                    .behind(branch)
                } else if branch.name == GitRepository.prodBranch {
                    .releaseOnly
                } else {
                    .ready(branch)
                }

            case .detached:
                .noBranch
        }
    }
}
