//
//  WaitingSection.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct WaitingSection: View {
    @Environment(ProjectStore.self) private var store: ProjectStore
    let search: String

    var body: some View {
        let waiting: [(project: Project, snapshot: ProjectSnapshot)] = self.store.waiting.filter { project, snapshot in
            snapshot.waiting.contains { $0.matches(self.search, in: project) }
        }

        Section {
            // A project that could not be read may still have something waiting.
            if waiting.isEmpty, self.search.isEmpty, self.store.unreadable.isEmpty {
                Label("Everything is pushed", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
            ForEach(waiting, id: \.project.id) { project, snapshot in
                WaitingProjectRows(project: project, snapshot: snapshot, search: self.search)
            }
        } header: {
            SectionHeader(title: "Waiting", count: waiting.reduce(0) { $0 + $1.snapshot.waiting.count })
        }
    }
}
