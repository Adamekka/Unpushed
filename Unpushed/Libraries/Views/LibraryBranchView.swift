//
//  LibraryBranchView.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct LibraryBranchView: View {
    let branch: TrackedLibraryBranch
    let threads: Project.Threads

    var body: some View {
        let makers: [T3Thread] = self.threads.makers(of: self.branch.branch?.commits ?? [])

        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(self.branch.pin.library)
                        .font(.title3.weight(.semibold))
                    Text(self.branch.pin.branch)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                Spacer()
                switch self.threads {
                    case .known, .unknown:
                        OpenInT3CodeButton(project: self.branch.project, threads: makers)

                    case .reading:
                        ProgressView()
                            .controlSize(.small)
                }
            }
            ForEach(makers) { thread in
                T3ThreadRow(thread: thread, project: self.branch.project)
            }
            HStack(spacing: 6) {
                if self.branch.users.isEmpty {
                    Text("Not used by any project")
                        .foregroundStyle(.secondary)
                } else {
                    Text("Used by")
                        .foregroundStyle(.secondary)
                    ForEach(self.branch.users) { user in
                        Text("\(user.projectName) \(Text(user.branchName).foregroundStyle(.secondary))")
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(.quaternary, in: .capsule)
                    }
                }
            }
            switch self.branch.stage {
                case .merged:
                    Label("Already on main. These projects can go back to main.", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)

                case .notFound:
                    Label(
                        "Branch not found. Check that its changes are on main.",
                        systemImage: "questionmark.circle.fill",
                    )
                    .foregroundStyle(.orange)

                case let .onlyOnThisMac(branch):
                    CommitLane(
                        title: "This Mac",
                        caption: "\(branch.commits.count.counting("commit")) not on main, \(branch.unpushedCount) not pushed",
                        color: .orange,
                        commits: branch.commits[...],
                        projectID: self.branch.project.id,
                    )

                case let .published(branch):
                    CommitLane(
                        title: "GitHub",
                        caption: "\(branch.commits.count.counting("commit")) not on main",
                        color: .purple,
                        commits: branch.commits[...],
                        projectID: self.branch.project.id,
                    )
            }
        }
        .projectContextMenu(self.branch.project, threads: makers)
    }
}
