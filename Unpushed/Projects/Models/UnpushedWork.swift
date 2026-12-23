//
//  UnpushedWork.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation

/// Unpushed commits of a project's checked-out branch.
nonisolated struct UnpushedWork: Identifiable {
    /// Commits in a row that the same threads made.
    struct Part: Identifiable {
        /// More than one when two agents committed at the same moment. Empty when no agent made the commits.
        let threads: [T3Thread]
        /// Newest first, at least one.
        let commits: [Commit]

        /// Stays the same while an agent adds commits.
        var id: Commit.ID {
            self.commits[self.commits.count - 1].id
        }
    }

    let project: Project
    let snapshot: ProjectSnapshot
    /// Newest first, at least one.
    let parts: [Part]

    var id: Project.ID {
        self.project.id
    }

    /// Newest first, at least one.
    var commits: [Commit] {
        self.parts.flatMap(\.commits)
    }

    /// The one with the newest commit comes first.
    var threads: [T3Thread] {
        self.parts.flatMap(\.threads).uniqued
    }

    /// The parts with only the commits that match. Finds a thread's commits by its title too.
    func parts(matching search: String) -> [Part] {
        self.parts.compactMap { part in
            let isThreadFound: Bool = part.threads.contains { $0.title.localizedStandardContains(search) }
            let commits: [Commit] = part.commits.filter { isThreadFound || $0.matches(search, in: self.project) }
            return commits.isEmpty ? nil : Part(threads: part.threads, commits: commits)
        }
    }
}
