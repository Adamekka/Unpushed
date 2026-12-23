//
//  ProjectEnvironmentsView.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct ProjectEnvironmentsView: View {
    /// Enough of prod to see where the new commits continue from.
    private static let releasedCount: Int = 3

    let project: Project
    let environments: Environments.Pair

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(self.project.name)
                    .font(.title3.weight(.semibold))
                Spacer()
                OpenInT3CodeButton(project: self.project, threads: self.project.unpushedThreads)
                ReleaseButton(project: self.project, environments: self.environments)
            }
            if self.environments.state == .blocked {
                Label(
                    "Prod has \(self.environments.prodOnlyCount.counting("commit")) that staging does not. Add them to staging before releasing.",
                    systemImage: "exclamationmark.triangle.fill",
                )
                .foregroundStyle(.red)
            }
            PushProgressRow(project: self.project)
            ProjectProblemRow(project: self.project)
            VStack(alignment: .leading, spacing: 0) {
                if !self.environments.unpushed.isEmpty {
                    CommitLane(
                        title: "This Mac",
                        caption: "\(self.environments.unpushed.count.counting("commit")) not pushed",
                        color: .orange,
                        commits: self.environments.unpushed[...],
                        projectID: self.project.id,
                    )
                }
                if self.environments.state == .upToDate {
                    CommitLane(
                        title: "Staging and prod",
                        caption: "Same commits",
                        color: .green,
                        commits: self.environments.released.prefix(Self.releasedCount),
                        projectID: self.project.id,
                    )
                } else {
                    if !self.environments.unreleased.isEmpty {
                        CommitLane(
                            title: "Staging",
                            caption: "\(self.environments.unreleased.count.counting("commit")) not on prod",
                            color: .blue,
                            commits: self.environments.unreleased[...],
                            projectID: self.project.id,
                        )
                    }
                    CommitLane(
                        title: "Prod",
                        caption: "Latest commits",
                        color: .green,
                        commits: self.environments.released.prefix(Self.releasedCount),
                        projectID: self.project.id,
                    )
                }
            }
        }
        .projectContextMenu(self.project, threads: self.project.unpushedThreads)
    }
}
