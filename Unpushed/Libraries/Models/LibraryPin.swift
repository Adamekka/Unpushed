//
//  LibraryPin.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

/// A project's dependency on a branch of a shared library other than its main branch.
nonisolated struct LibraryPin: Hashable {
    /// The library's repository name.
    let library: String
    let branch: String
}
