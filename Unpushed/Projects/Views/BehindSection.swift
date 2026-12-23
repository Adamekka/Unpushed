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
        let behind: [(project: Project, snapshot: ProjectSnapshot)] = self.store.behind.filter { project, _ in
            self.search.isEmpty || project.name.localizedStandardContains(self.search)
        }

        if !behind.isEmpty {
            Section("Behind GitHub") {
                ForEach(behind, id: \.project.id) { project, snapshot in
                    ProjectHeader(project: project, snapshot: snapshot, threads: project.unpushedThreads) {
                        PullButton(project: project, snapshot: snapshot)
                    }
                }
            }
        }
    }
}
