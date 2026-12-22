//
//  SettledSection.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct SettledSection: View {
    @Environment(ProjectStore.self) private var store: ProjectStore
    let search: String

    var body: some View {
        let settled: [(project: Project, commit: Commit)] = self.store
            .settled
            .filter { project, commit in
                commit.matches(self.search, in: project)
            }

        if !settled.isEmpty {
            Section("Settled") {
                ForEach(settled, id: \.commit.id) { project, commit in
                    CommitRow(commit: commit, projectName: project.name)
                        .foregroundStyle(.secondary)
                        .tag(ListSelection.commit(commit, project: project.id, section: .settled))
                }
            }
        }
    }
}
