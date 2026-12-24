//
//  OtherBranchesSection.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct OtherBranchesSection: View {
    @Environment(ProjectStore.self) private var store: ProjectStore
    let search: String
    @Binding var isExpanded: Bool
    let threads: Project.Threads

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
                // Disabling the selection of a group would disable it for its commits too. Its title has no tag, so it
                // cannot be selected anyway.
                DisclosureGroup(isExpanded: self.$isExpanded) {
                    switch self.threads {
                        case .known:
                            EmptyView()

                        case .reading:
                            CheckingThreadsRow()
                                .selectionDisabled()

                        case let .unknown(problem):
                            ProblemButton(problem: problem)
                                .selectionDisabled()
                    }
                    ForEach(projects, id: \.project.id) { project, branches in
                        DisclosureGroup {
                            ForEach(branches) { branch in
                                DisclosureGroup {
                                    ForEach(branch.commits) { commit in
                                        CommitRow(commit: commit, projectName: nil)
                                            .tag(ListSelection.commit(
                                                commit,
                                                project: project.id,
                                                section: .otherBranches,
                                            ))
                                    }
                                } label: {
                                    let makers: [T3Thread] = self.threads.makers(of: branch.commits)
                                    VStack(alignment: .leading, spacing: 3) {
                                        self.row(branch.name, count: branch.commits.count)
                                        ForEach(makers) { thread in
                                            T3ThreadRow(thread: thread, project: project)
                                                .font(.caption)
                                        }
                                    }
                                    .projectContextMenu(project, threads: makers)
                                }
                            }
                        } label: {
                            self.row(project.name, count: branches.reduce(0) { $0 + $1.commits.count })
                                .projectContextMenu(project, threads: [])
                        }
                    }
                } label: {
                    SectionHeader(
                        title: "Other branches",
                        count: projects.flatMap(\.branches).reduce(0) { $0 + $1.commits.count },
                    )
                }
            }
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
