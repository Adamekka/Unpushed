//
//  ListSelection.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

nonisolated enum ListSelection: Hashable {
    /// Where the commit is listed. The same commit can be both settled and on another branch.
    enum Section: Hashable {
        case incoming
        case otherBranches
        case settled
        case waiting
    }

    case commit(Commit, project: Project.ID, section: Section)
    /// Staging and prod of all projects.
    case environments
    case libraryBranches
    case push(PushRun)
}
