//
//  LibraryBranchesView.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

/// Changes to the shared libraries that are not on their main branch yet, and who already depends on them.
struct LibraryBranchesView: View {
    @Environment(ProjectStore.self) private var store: ProjectStore
    @State private var threads: Project.Threads = .reading

    var body: some View {
        let commits: [Commit] = self.store.libraryBranches.flatMap { $0.branch?.commits ?? [] }

        ScrollView {
            LazyVStack(alignment: .leading, spacing: 32) {
                // The list hides this page then, but it can still be open.
                if self.store.libraryBranches.isEmpty {
                    Text("No library branches")
                        .foregroundStyle(.secondary)
                }
                if let problem: Problem = self.threads.problem {
                    ProblemButton(problem: problem)
                }
                ForEach(self.store.libraryBranches) { branch in
                    LibraryBranchView(branch: branch, threads: self.threads)
                }
            }
            .padding(24)
        }
        .background(.background)
        .navigationTitle("Library branches")
        .commitLinkDestination()
        .task(id: commits.map(\.id)) {
            await self.store.keepReadingThreads(ofBranchesWith: commits) { self.threads = $0 }
        }
    }
}
