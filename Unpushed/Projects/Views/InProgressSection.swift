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

    @Environment(ProjectStore.self) private var store: ProjectStore
    let search: String
    @State private var isExpanded: Bool = false

    var body: some View {
        // One list of all rows. With a list for each project inside another list, SwiftUI leaves an empty space instead
        // of the commits an agent adds to an open group.
        let rows: [Row] = self.store.inProgress.flatMap { work in
            work.parts(matching: self.search).map { Row(project: work.project, part: $0) }
        }

        if !rows.isEmpty {
            Section {
                DisclosureGroup(isExpanded: self.$isExpanded) {
                    ForEach(rows) { row in
                        DisclosureGroup {
                            ForEach(row.part.commits) { commit in
                                CommitRow(commit: commit, projectName: nil)
                                    .tag(ListSelection.commit(commit, project: row.project.id, section: .waiting))
                            }
                        } label: {
                            self.label(for: row.part, of: row.project)
                        }
                        .selectionDisabled()
                    }
                } label: {
                    SectionHeader(
                        title: "In progress",
                        count: rows.reduce(0) { $0 + $1.part.commits.count },
                    )
                }
                .selectionDisabled()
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
                HStack(spacing: 6) {
                    T3ThreadButton(thread: thread)
                    Spacer(minLength: 0)
                    Text(thread.statusText)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                }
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
