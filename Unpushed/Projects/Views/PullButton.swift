//
//  PullButton.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct PullButton: View {
    @Environment(ProjectStore.self) private var store: ProjectStore
    let project: Project
    let snapshot: ProjectSnapshot

    var body: some View {
        Button("Pull \(self.snapshot.incoming.count)") { self.store.pull(self.project) }
            .buttonStyle(.borderedProminent)
            // Pulling replaces the unpushed commits, also the ones an agent is still working on.
            .disabled(self.project.workInProgress != nil)
    }
}
