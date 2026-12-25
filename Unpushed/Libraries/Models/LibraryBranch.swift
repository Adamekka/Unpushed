//
//  LibraryBranch.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

/// A branch of a shared library, compared with its main branch on GitHub.
nonisolated struct LibraryBranch: Equatable {
    let name: String
    /// What main lacks, newest first, without the ones that reached main under another SHA through a rebase.
    let commits: [Commit]
    let unpushedCount: Int
}
