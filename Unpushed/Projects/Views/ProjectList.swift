//
//  ProjectList.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

// MARK: - ProjectList

struct ProjectList: View {
    @Environment(ProjectStore.self) private var store: ProjectStore
    @Binding var selection: ListSelection?
    @State private var search: String = ""
    @State private var areOtherBranchesExpanded: Bool = false
    @State private var otherBranchThreads: Project.Threads = .reading

    var body: some View {
        // Not only the ones the search finds, or every letter would ask T3 Code again.
        let otherCommits: [Commit] = self.store.withOtherBranches.flatMap(\.snapshot.otherBranches).flatMap(\.commits)

        List(selection: self.$selection) {
            if self.search.isEmpty {
                Label("Staging and prod", systemImage: "arrow.triangle.branch")
                    .badge(self.store.withEnvironments.count { $0.environments.state == .ready })
                    .tag(ListSelection.environments)
                if !self.store.libraryBranches.isEmpty {
                    Label("Library branches", systemImage: "shippingbox")
                        .badge(self.store.libraryBranches.count)
                        .tag(ListSelection.libraryBranches)
                }
            }
            if !self.store.unreadable.isEmpty {
                Section("Could not read") {
                    ForEach(self.store.unreadable, id: \.project.id) { project, problem in
                        ProblemButton(problem: problem)
                            .projectContextMenu(project, threads: [])
                    }
                }
            }
            WaitingSection(search: self.search)
            BehindSection(search: self.search)
            InProgressSection(search: self.search)
            OtherBranchesSection(
                search: self.search,
                isExpanded: self.$areOtherBranchesExpanded,
                threads: self.otherBranchThreads,
            )
            SettledSection(search: self.search)
        }
        // Not in the section, because the list removes rows that are scrolled away, and their tasks end with them.
        .task(id: self.areOtherBranchesExpanded ? otherCommits.map(\.id) : []) {
            if self.areOtherBranchesExpanded {
                await self.store.keepReadingThreads(ofBranchesWith: otherCommits) { self.otherBranchThreads = $0 }
            }
        }
        // The standard sidebar rows leave room for a third fewer commits.
        .environment(\.sidebarRowSize, .small)
        .font(.body)
        .searchable(text: self.$search, placement: .sidebar, prompt: "Search commits")
        .safeAreaInset(edge: .bottom, spacing: 0) {
            FetchStatusBar()
        }
    }
}

nonisolated extension Commit {
    /// Matches everything when the search is empty.
    func matches(_ search: String, in project: Project) -> Bool {
        search.isEmpty
            || self.subject.localizedStandardContains(search)
            || project.name.localizedStandardContains(search)
            || self.id.hasPrefix(search.lowercased())
    }
}
