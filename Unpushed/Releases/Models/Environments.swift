//
//  Environments.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

/// The `staging` and `prod` branches on GitHub.
nonisolated enum Environments: Equatable {
    struct Pair: Equatable {
        let stagingCommit: Commit
        let prodCommit: Commit
        /// Commits of this Mac's staging branch that are not on GitHub, newest first.
        let unpushed: [Commit]
        /// Commits on staging that prod does not have, newest first.
        let unreleased: [Commit]
        /// How many commits only prod has. Any of them blocks a fast-forward.
        let prodOnlyCount: Int
        /// Recent commits on prod, newest first.
        let released: [Commit]

        var state: State {
            if self.prodOnlyCount > 0 {
                .blocked
            } else if self.unreleased.isEmpty {
                .upToDate
            } else {
                .ready
            }
        }
    }

    enum State {
        /// Prod has commits that staging lacks, so moving prod to staging would drop them.
        case blocked
        case ready
        case upToDate
    }

    case notUsed
    case used(Pair)
}
