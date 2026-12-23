//
//  OtherBranchesSection.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct OtherBranchesSection: View {
    @Environment(ProjectStore.self) private var store: ProjectStore
    let search: String
    @State private var isExpanded: Bool = false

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
                DisclosureGroup(isExpanded: self.$isExpanded) {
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
                                    self.row(branch.name, count: branch.commits.count)
                                }
                                .selectionDisabled()
                            }
                        } label: {
                            self.row(project.name, count: branches.reduce(0) { $0 + $1.commits.count })
                                .projectContextMenu(project, threads: [])
                        }
                        .selectionDisabled()
                    }
                } label: {
                    SectionHeader(
                        title: "Other branches",
                        count: projects.flatMap(\.branches).reduce(0) { $0 + $1.commits.count },
                    )
                }
                .selectionDisabled()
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
