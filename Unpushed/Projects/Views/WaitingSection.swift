//
//  WaitingSection.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct WaitingSection: View {
    @Environment(ProjectStore.self) private var store: ProjectStore
    let search: String

    var body: some View {
        let waiting: [(work: UnpushedWork, parts: [UnpushedWork.Part], incoming: [Commit])] = self.store
            .waiting
            .compactMap { work in
                let parts: [UnpushedWork.Part] = work.parts(matching: self.search)
                let incoming: [Commit] = work.snapshot.incoming.filter { $0.matches(self.search, in: work.project) }
                return parts.isEmpty && incoming.isEmpty ? nil : (work, parts, incoming)
            }
        let pushes: [Project] = self.store.pushesOfUnfinishedWork.filter { project in
            self.search.isEmpty || project.name.localizedStandardContains(self.search)
        }

        Section {
            if let problem: Problem = self.store.threadsProblem {
                ProblemButton(problem: problem)
            }
            if self.store.isReadingThreads {
                CheckingThreadsRow()
            } else if waiting.isEmpty, pushes.isEmpty, self.search.isEmpty, self.store.unreadable.isEmpty {
                // A project that could not be read may still have something waiting.
                Label(
                    self.store.inProgress.isEmpty ? "Everything is pushed" : "Nothing is waiting",
                    systemImage: "checkmark.circle.fill",
                )
                .foregroundStyle(.green)
            }
            ForEach(pushes) { project in
                VStack(alignment: .leading, spacing: 4) {
                    Text(project.name)
                        .font(.headline)
                        .lineLimit(1)
                    PushProgressRow(project: project)
                    ProjectProblemRow(project: project)
                }
                .padding(.top, 6)
                .projectContextMenu(project, threads: project.unpushedThreads)
                .selectionDisabled()
            }
            ForEach(waiting, id: \.work.id) { work, parts, incoming in
                WaitingProjectRows(work: work, parts: parts, incoming: incoming)
            }
        } header: {
            if self.store.isReadingThreads {
                // Some of the commits are not counted yet.
                Text("Waiting")
            } else {
                SectionHeader(title: "Waiting", count: waiting.flatMap(\.parts).reduce(0) { $0 + $1.commits.count })
            }
        }
    }
}
