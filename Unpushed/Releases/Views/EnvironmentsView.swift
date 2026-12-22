//
//  EnvironmentsView.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

/// Every project's commits on their way from this Mac through staging to prod.
struct EnvironmentsView: View {
    @Environment(ProjectStore.self) private var store: ProjectStore

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 32) {
                ForEach(self.store.withEnvironments, id: \.project.id) { project, environments in
                    ProjectEnvironmentsView(project: project, environments: environments)
                }
            }
            .padding(24)
        }
        .background(.background)
        .navigationTitle("Staging and prod")
        .commitLinkDestination()
    }
}
