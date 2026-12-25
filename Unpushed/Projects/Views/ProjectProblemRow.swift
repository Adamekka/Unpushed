//
//  ProjectProblemRow.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

/// Why the last pull, push or release of a project failed. Shows nothing without a problem.
struct ProjectProblemRow: View {
    @Environment(ProjectStore.self) private var store: ProjectStore
    let project: Project

    var body: some View {
        if let problem: Problem = self.project.problem {
            HStack(alignment: .top, spacing: 6) {
                if
                    let run: PushRun = self.store.pushRuns[self.project.id],
                    case .failed(problem) = run.state
                {
                    ProblemLabel(problem: problem) {
                        // The page of the push shows more than a popover can. Pulling and preparing a release have no
                        // page.
                        Button("Show All") { self.store.selection = .push(run) }
                    }
                } else {
                    ProblemRow(problem: problem)
                }
                Spacer(minLength: 0)
                Button("Dismiss", systemImage: "xmark") { self.store.dismissProblem(of: self.project) }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    .help("Dismiss")
            }
        }
    }
}
