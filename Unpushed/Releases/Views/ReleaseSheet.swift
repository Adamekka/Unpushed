//
//  ReleaseSheet.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct ReleaseSheet: View {
    @Environment(ProjectStore.self) private var store: ProjectStore
    @Environment(\.dismiss) private var dismiss: DismissAction
    let candidate: ReleaseCandidate

    var body: some View {
        let commits: [Commit] = self.candidate.environments.unreleased

        VStack(alignment: .leading, spacing: 14) {
            Text("Release \(self.candidate.projectName) to prod")
                .font(.title3.weight(.semibold))
            List(commits) { commit in
                CommitRow(commit: commit, projectName: nil)
            }
            .listStyle(.bordered)
            .frame(height: min(CGFloat(commits.count) * 28 + 12, 340))
            if !self.candidate.environments.unpushed.isEmpty {
                Label(
                    "\(self.candidate.environments.unpushed.count.counting("unpushed commit")) on this Mac will not be released.",
                    systemImage: "info.circle",
                )
                .foregroundStyle(.secondary)
            }
            LibraryPinLabels(pins: self.candidate.libraryPins)
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { self.dismiss() }
                    .keyboardShortcut(.cancelAction)
                // No Return shortcut: a stray key press must not change production.
                Button("Release \(commits.count.counting("Commit"))") {
                    self.store.release(self.candidate)
                    self.dismiss()
                }
                .buttonStyle(.borderedProminent)
            }
        }
        .padding(20)
        .frame(width: 620)
    }
}
