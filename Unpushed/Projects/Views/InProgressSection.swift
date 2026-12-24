//
//  InProgressSection.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct InProgressSection: View {
    private struct Row: Identifiable {
        let project: Project
        let part: UnpushedWork.Part

        /// Two clones of one repository can have the same commits.
        var id: [String] {
            [self.project.name, self.part.id]
        }
    }

    private struct Group: Hashable {
        let project: Project.ID
        /// Not a commit, or the group would close whenever its agent rewrites that one.
        let threads: Set<T3Thread.ID>
    }

    @Environment(ProjectStore.self) private var store: ProjectStore
    let search: String
    @State private var isExpanded: Bool = false
    @State private var expandedGroups: Set<Group> = []

    var body: some View {
        // One list of all rows. With a list for each project inside another list, SwiftUI leaves an empty space instead
        // of the commits an agent adds to an open group.
        let rows: [Row] = self.store.inProgress.flatMap { work in
            work.parts(matching: self.search).map { Row(project: work.project, part: $0) }
        }

        if !rows.isEmpty {
            Section {
                ExpandableTitle(name: "In progress", isExpanded: self.$isExpanded) {
                    SectionHeader(
                        title: "In progress",
                        count: rows.reduce(0) { $0 + $1.part.commits.count },
                    )
                }
                if self.isExpanded {
                    ForEach(rows) { row in
                        let group: Group = .init(project: row.project.id, threads: Set(row.part.threads.map(\.id)))
                        ExpandableTitle(name: row.project.name, isExpanded: self.$expandedGroups[contains: group]) {
                            self.label(for: row.part, of: row.project)
                        }
                        if self.expandedGroups.contains(group) {
                            ForEach(row.part.commits) { commit in
                                CommitRow(commit: commit, projectName: nil)
                                    .tag(ListSelection.commit(commit, project: row.project.id, section: .waiting))
                            }
                            .padding(.leading, 24)
                        }
                    }
                    .padding(.leading, 12)
                }
            }
        }
    }

    private func label(for part: UnpushedWork.Part, of project: Project) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(project.name)
                    .fontWeight(.medium)
                    .lineLimit(1)
                Spacer()
                Text(part.commits.count, format: .number)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            ForEach(part.threads) { thread in
                T3ThreadRow(thread: thread, project: project)
                    .font(.caption)
            }
            if part.threads.allSatisfy(\.isFinished) {
                Text("On top of unfinished commits")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
        .projectContextMenu(project, threads: part.threads)
    }
}
