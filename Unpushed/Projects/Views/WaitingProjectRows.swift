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

    private var snapshot: ProjectSnapshot {
        self.work.snapshot
    }

    var body: some View {
        let commits: [Commit] = self.parts.flatMap(\.commits)
        let hiddenCount: Int = self.isExpanded ? 0 : max(0, commits.count - Self.collapsedCount)
        let shown: Set<Commit> = .init(commits.dropLast(hiddenCount))

        self.header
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

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Text(self.project.name)
                    .font(.headline)
                    .lineLimit(1)
                    .layoutPriority(1)
                Text(self.caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
                HStack(spacing: 8) {
                    OpenInT3CodeButton(project: self.project)
                    switch self.project.activity {
                        case .finishing:
                            ProgressView()
                                .controlSize(.small)

                        case .idle:
                            // The number matters while a search or "Show More" hides some of the commits.
                            Button("Push \(self.work.commits.count)") { self.store.push(self.work) }
                                .buttonStyle(.borderedProminent)
                                .disabled(!self.canPush)

                        case .preparingRelease, .pushing, .releasing:
                            ProgressView()
                                .controlSize(.small)
                            Button("Stop") { self.store.stop(self.project) }
                    }
                }
                // A narrow sidebar shortens the branch, never the number of commits about to be pushed.
                .fixedSize()
            }
            if self.snapshot.behindCount > 0 {
                Label(
                    "Pull first. GitHub has \(self.snapshot.behindCount.counting("new commit")).",
                    systemImage: "arrow.down.circle",
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            if self.snapshot.pushState == .releaseOnly {
                Label("Prod can only be updated from Staging and prod.", systemImage: "lock")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            LibraryPinLabels(pins: self.snapshot.headID.flatMap { self.snapshot.libraryPins[$0] } ?? [])
            PushProgressRow(project: self.project)
            ProjectProblemRow(project: self.project)
        }
        .padding(.top, 6)
        .projectContextMenu(self.project)
        .selectionDisabled()
    }

    private var canPush: Bool {
        switch self.snapshot.pushState {
            case .behind, .noBranch, .releaseOnly:
                false

            case .ready:
                true
        }
    }

    private var caption: String {
        let branch: String = switch self.snapshot.checkout {
            case let .branch(branch):
                branch.name

            case .detached:
                String(localized: "no branch")
        }
        return self.snapshot.uncommittedCount == 0
            ? branch
            : String(localized: "\(branch), \(self.snapshot.uncommittedCount) uncommitted")
    }
}
