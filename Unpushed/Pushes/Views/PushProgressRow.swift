//
//  PushProgressRow.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

/// What a running push does right now, for the lists. Opens its page.
struct PushProgressRow: View {
    @Environment(ProjectStore.self) private var store: ProjectStore
    let project: Project

    var body: some View {
        if let run: PushRun = self.store.pushRuns[self.project.id], case .running = run.state {
            Button {
                self.store.selection = .push(run)
            } label: {
                HStack(spacing: 6) {
                    if let (name, start) = self.currentStep(of: run) {
                        Text(name)
                            .fontWeight(.semibold)
                        Text(start, style: .timer)
                            .monospacedDigit()
                    }
                    Text(run.latestLine)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .foregroundStyle(.secondary)
                }
                .font(.caption)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Show progress")
        }
    }

    private func currentStep(of run: PushRun) -> (name: String, start: Date)? {
        for check in run.checks {
            if case let .running(since) = check.state {
                return (check.name, since)
            }
        }
        if case let .running(since) = run.upload {
            return ("GitHub", since)
        }
        return nil
    }
}
