//
//  ReleaseCandidate.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation

/// A release read from GitHub just now, waiting for confirmation.
nonisolated struct ReleaseCandidate: Identifiable {
    let projectID: Project.ID
    let projectName: String
    let environments: Environments.Pair
    let libraryPins: [LibraryPin]

    var id: String {
        self.environments.stagingCommit.id
    }
}
