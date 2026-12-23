//
//  View.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

extension View {
    /// Shows a commit when its row in a `CommitLane` is clicked.
    func commitLinkDestination() -> some View {
        self.navigationDestination(for: CommitLink.self) { link in
            CommitView(commit: link.commit, projectID: link.projectID)
        }
    }

    /// `threads` are the ones behind the row.
    func projectContextMenu(_ project: Project, threads: [T3Thread]) -> some View {
        self.contextMenu {
            OpenInT3CodeButton(project: project, threads: threads)
            Button("Show in Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([project.id])
            }
            Link("Open on GitHub", destination: Organization.page(ofRepository: project.repository.name))
            Divider()
            DisableProjectButton(project: project)
        }
    }
}
