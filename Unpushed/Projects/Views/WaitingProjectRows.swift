//
//  WaitingProjectRows.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct WaitingProjectRows: View {
    private static let collapsedCount: Int = 5

    @Environment(ProjectStore.self) private var store: ProjectStore
    let work: UnpushedWork
    /// What a search leaves of the work.
    let parts: [UnpushedWork.Part]
    @State private var isExpanded: Bool = false

    private var project: Project {
        self.work.project
    }

    var body: some View {
        let commits: [Commit] = self.parts.flatMap(\.commits)
        let hiddenCount: Int = self.isExpanded ? 0 : max(0, commits.count - Self.collapsedCount)
        let shown: Set<Commit> = .init(commits.dropLast(hiddenCount))

        ProjectHeader(project: self.project, snapshot: self.work.snapshot, threads: self.work.threads) { self.action }
        ForEach(self.parts) { part in
            let commits: [Commit] = part.commits.filter(shown.contains)
            if !commits.isEmpty {
                ForEach(part.threads) { thread in
                    T3ThreadButton(thread: thread)
                        .font(.caption)
                        .padding(.leading, 12)
                        .selectionDisabled()
                }
                ForEach(commits) { commit in
                    CommitRow(commit: commit, projectName: nil)
                        .padding(.leading, 12)
                        .tag(ListSelection.commit(commit, project: self.project.id, section: .waiting))
                }
            }
        }
        if hiddenCount > 0 {
            Button("Show \(hiddenCount) More") { self.isExpanded = true }
                .buttonStyle(.link)
                .padding(.leading, 12)
        }
    }

    @ContentBuilder private var action: some View {
        // The number matters while a search or "Show More" hides some of the commits.
        let push: some View = Button("Push \(self.work.commits.count)") { self.store.push(self.work) }
            .buttonStyle(.borderedProminent)

        switch self.work.snapshot.pushState {
            case .behind:
                PullButton(project: self.project, snapshot: self.work.snapshot)

            case .noBranch, .releaseOnly:
                push.disabled(true)

            case .ready:
                push
        }
    }
}
