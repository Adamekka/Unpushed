//
//  CommitDetails.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

nonisolated struct CommitDetails {
    /// The commit message without its subject line.
    let body: String
    let files: [FileDiff]
}
