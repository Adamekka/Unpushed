//
//  BehindSection.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

/// Projects that only have to be pulled. The ones with waiting commits offer Pull there.
struct BehindSection: View {
    @Environment(ProjectStore.self) private var store: ProjectStore
    let search: String

    var body: some View {
        let behind: [(project: Project, snapshot: ProjectSnapshot, incoming: [Commit])] = self.store
            .behind
            .compactMap { project, snapshot in
                let incoming: [Commit] = snapshot.incoming.filter { $0.matches(self.search, in: project) }
                return incoming.isEmpty ? nil : (project, snapshot, incoming)
            }

        if !behind.isEmpty {
            Section("Behind GitHub") {
                ForEach(behind, id: \.project.id) { project, snapshot, incoming in
                    ProjectHeader(project: project, snapshot: snapshot, threads: project.unpushedThreads) {
                        PullButton(project: project, snapshot: snapshot)
                    }
                    IncomingCommitRows(project: project, commits: incoming)
                }
            }
        }
    }
}
