//
//  IncomingCommitRows.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

/// What Pull would bring from GitHub.
struct IncomingCommitRows: View {
    let project: Project
    /// What a search leaves of the commits.
    let commits: [Commit]
    @State private var isExpanded: Bool = false

    var body: some View {
        let hiddenCount: Int = self.isExpanded ? 0 : max(0, self.commits.count - ShowMoreButton.collapsedCount)

        ForEach(self.commits.dropLast(hiddenCount)) { commit in
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Image(systemName: "arrow.down")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .help("On GitHub, not on this Mac")
                    .accessibilityLabel("On GitHub, not on this Mac")
                CommitRow(commit: commit, projectName: nil)
            }
            .padding(.leading, 12)
            .tag(ListSelection.commit(commit, project: self.project.id, section: .incoming))
        }
        ShowMoreButton(hiddenCount: hiddenCount, isExpanded: self.$isExpanded)
    }
}
