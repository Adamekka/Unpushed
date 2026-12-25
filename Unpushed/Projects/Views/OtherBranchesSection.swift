//
//  OtherBranchesSection.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct OtherBranchesSection: View {
    private enum Group: Hashable {
        case branch(OtherBranch.ID, project: Project.ID)
        case project(Project.ID)
    }

    @Environment(ProjectStore.self) private var store: ProjectStore
    let search: String
    @Binding var isExpanded: Bool
    let threads: Project.Threads
    @State private var expandedGroups: Set<Group> = []

    var body: some View {
        let projects: [(project: Project, branches: [OtherBranch])] = self.store
            .withOtherBranches
            .compactMap { project, snapshot in
                let branches: [OtherBranch] = snapshot.otherBranches.filter { branch in
                    self.search.isEmpty || branch.name.localizedStandardContains(self.search)
                        || branch.commits.contains { $0.matches(self.search, in: project) }
                }
                return branches.isEmpty ? nil : (project: project, branches: branches)
            }

        if !projects.isEmpty {
            Section {
                ExpandableTitle(name: "Other branches", isExpanded: self.$isExpanded) {
                    SectionHeader(
                        title: "Other branches",
                        count: projects.flatMap(\.branches).reduce(0) { $0 + $1.commits.count },
                    )
                }
                if self.isExpanded {
                    switch self.threads {
                        case .known:
                            EmptyView()

                        case .reading:
                            CheckingThreadsRow()
                                .padding(.leading, 24)

                        case let .unknown(problem, _):
                            ProblemButton(problem: problem)
                                .padding(.leading, 24)
                    }
                    ForEach(projects, id: \.project.id) { project, branches in
                        ExpandableTitle(
                            name: project.name,
                            isExpanded: self.$expandedGroups[contains: .project(project.id)],
                        ) {
                            self.row(project.name, count: branches.reduce(0) { $0 + $1.commits.count })
                                .projectContextMenu(project, threads: [])
                        }
                        if self.expandedGroups.contains(.project(project.id)) {
                            ForEach(branches) { branch in
                                self.rows(of: branch, in: project)
                            }
                            .padding(.leading, 12)
                        }
                    }
                    .padding(.leading, 12)
                }
            }
        }
    }

    @ContentBuilder
    private func rows(of branch: OtherBranch, in project: Project) -> some View {
        let group: Group = .branch(branch.id, project: project.id)
        let makers: [T3Thread] = self.threads.makers(of: branch.commits)

        ExpandableTitle(name: branch.name, isExpanded: self.$expandedGroups[contains: group]) {
            VStack(alignment: .leading, spacing: 3) {
                self.row(branch.name, count: branch.commits.count)
                ForEach(makers) { thread in
                    T3ThreadRow(thread: thread, project: project)
                        .font(.caption)
                }
            }
            .projectContextMenu(project, threads: makers)
        }
        if self.expandedGroups.contains(group) {
            ForEach(branch.commits) { commit in
                CommitRow(commit: commit, projectName: nil)
                    .tag(ListSelection.commit(commit, project: project.id, section: .otherBranches))
            }
            .padding(.leading, 24)
        }
    }

    private func row(_ name: String, count: Int) -> some View {
        HStack {
            Text(name)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            Text(count, format: .number)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
    }
}
