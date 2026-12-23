//
//  ProjectHeader.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

/// The name and state of a project's checked-out branch, with what can be done about it.
struct ProjectHeader<Action: View>: View {
    @Environment(ProjectStore.self) private var store: ProjectStore
    let project: Project
    let snapshot: ProjectSnapshot
    let threads: [T3Thread]
    /// Shown while nothing else is running in the project.
    @ContentBuilder let action: Action

    var body: some View {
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
                    OpenInT3CodeButton(project: self.project, threads: self.threads)
                    switch self.project.activity {
                        case .finishing:
                            ProgressView()
                                .controlSize(.small)

                        case .idle:
                            self.action

                        case .preparingRelease, .pulling, .pushing, .releasing:
                            ProgressView()
                                .controlSize(.small)
                            Button("Stop") { self.store.stop(self.project) }
                    }
                }
                // A narrow sidebar shortens the branch, never the number of commits about to be pushed.
                .fixedSize()
            }
            switch self.snapshot.pushState {
                case .behind:
                    if self.project.workInProgress != nil {
                        Label("Pull after the work in progress is finished.", systemImage: "hourglass")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                case .noBranch, .ready:
                    EmptyView()

                case .releaseOnly:
                    Label("Prod can only be updated from Staging and prod.", systemImage: "lock")
                        .font(.caption)
                        .foregroundStyle(.secondary)
            }
            LibraryPinLabels(pins: self.snapshot.headID.flatMap { self.snapshot.libraryPins[$0] } ?? [])
            PushProgressRow(project: self.project)
            ProjectProblemRow(project: self.project)
        }
        .padding(.top, 6)
        .projectContextMenu(self.project, threads: self.threads)
        .selectionDisabled()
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
