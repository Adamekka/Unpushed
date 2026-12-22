//
//  LibraryBranchesView.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

/// Changes to the shared libraries that are not on their main branch yet, and who already depends on them.
struct LibraryBranchesView: View {
    @Environment(ProjectStore.self) private var store: ProjectStore

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 32) {
                // The list hides this page then, but it can still be open.
                if self.store.libraryBranches.isEmpty {
                    Text("No library branches")
                        .foregroundStyle(.secondary)
                }
                ForEach(self.store.libraryBranches) { branch in
                    LibraryBranchView(branch: branch)
                }
            }
            .padding(24)
        }
        .background(.background)
        .navigationTitle("Library branches")
        .commitLinkDestination()
    }
}
