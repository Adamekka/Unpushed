//
//  CommitLane.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

/// The commits up to one branch, drawn on a vertical line.
struct CommitLane: View {
    let title: LocalizedStringKey
    let caption: LocalizedStringKey
    let color: Color
    let commits: ArraySlice<Commit>
    let projectID: Project.ID

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text(self.title)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(self.color)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(self.color.opacity(0.16), in: .capsule)
                Text(self.caption)
                    .foregroundStyle(.secondary)
            }
            .padding(.bottom, 4)
            ForEach(self.commits) { commit in
                NavigationLink(value: CommitLink(commit: commit, projectID: self.projectID)) {
                    HStack(spacing: 14) {
                        Circle()
                            .fill(self.color)
                            .frame(width: 9, height: 9)
                        CommitRow(commit: commit, projectName: nil)
                    }
                    .padding(.vertical, 6)
                    .contentShape(.rect)
                    .background(alignment: .leading) {
                        Rectangle()
                            .fill(self.color.opacity(0.35))
                            .frame(width: 2)
                            .padding(.leading, 3.5)
                    }
                }
                .buttonStyle(.plain)
            }
            .padding(.leading, 10)
        }
        .padding(.bottom, 14)
    }
}
