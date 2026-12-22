//
//  CommitLink.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

nonisolated struct CommitLink: Hashable {
    let commit: Commit
    let projectID: Project.ID
}
