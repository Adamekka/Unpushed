//
//  PushView.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

/// Follows one push or release: its checks, what they print, and the result.
struct PushView: View {
    @Environment(ProjectStore.self) private var store: ProjectStore
    let run: PushRun

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 12) {
                    self.icon
                        .font(.title)
                        .frame(width: 30)
                    Text(self.title)
                        .font(.title2.weight(.semibold))
                    Spacer()
                    self.actions
                }
                VStack(alignment: .leading, spacing: 10) {
                    ForEach(self.run.checks) { check in
                        PushStepRow(name: check.name, state: check.state, duration: check.duration)
                    }
                    PushStepRow(name: "GitHub", state: self.run.upload, duration: nil)
                }
                .padding(.leading, 5)
                self.explanation
            }
            .padding(24)
            Divider()
            LogView(lines: self.run.log)
        }
        .background(.background)
        .animation(.default, value: self.run.checks.map(\.state))
        .navigationTitle(self.run.projectID.lastPathComponent)
        .toolbar {
            if let project: Project = self.project {
                OpenInT3CodeButton(project: project, threads: self.run.threads)
            }
        }
    }

    private var project: Project? {
        self.store.projects.first { $0.id == self.run.projectID }
    }

    @ContentBuilder private var icon: some View {
        switch self.run.state {
            case .failed:
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.red)

            case .running:
                ProgressView()
                    .controlSize(.small)

            case .stopped:
                Image(systemName: "stop.circle.fill")
                    .foregroundStyle(.secondary)

            case .succeeded:
                Image(systemName: "checkmark.circle.fill")
                    .foregroundStyle(.green)
        }
    }

    private var title: String {
        let commits: String = self.run.commits.count.counting("commit")
        return switch (self.run.state, self.run.destination) {
            case let (.failed(problem), _):
                problem.title

            case let (.running, .branch(name)):
                "Pushing \(commits) to \(name)"

            case (.running, .prod):
                "Releasing \(commits) to prod"

            case (.stopped, .branch):
                "Stopped before anything was pushed"

            case (.stopped, .prod):
                "Stopped before anything was released"

            case let (.succeeded, .branch(name)):
                "Pushed \(commits) to \(name)"

            case (.succeeded, .prod):
                "Released \(commits) to prod"
        }
    }

    @ContentBuilder private var actions: some View {
        if let project: Project = self.project {
            switch (self.run.state, project.activity) {
                case (.running, .pushing), (.running, .releasing):
                    Button("Stop") { self.store.stop(project) }

                case (.failed, .idle), (.stopped, .idle):
                    // A release needs its confirmation again.
                    if
                        case let .branch(name) = self.run.destination,
                        let snapshot: ProjectSnapshot = project.snapshot,
                        case let .ready(branch) = snapshot.pushState,
                        // Someone can check out another branch while this page is open.
                        branch.name == name
                    {
                        if
                            let new: Commit = snapshot.waiting.first(where: { !self.run.unpushed.contains($0) }),
                            project.pushableWork(from: new) != nil
                        {
                            // Usually an agent fixed what failed, and the user has not read that yet.
                            Button("Show New Commit") {
                                self.store.selection = .commit(new, project: project.id, section: .waiting)
                            }
                            .buttonStyle(.borderedProminent)
                        } else if let work: UnpushedWork = project.pushableWork(from: self.run.commits[0]) {
                            Button("Push \(work.commits.count) Again") { self.store.push(work) }
                                .buttonStyle(.borderedProminent)
                        }
                    }

                case (.failed, _), (.running, _), (.stopped, _), (.succeeded, _):
                    EmptyView()
            }
        }
    }

    @ContentBuilder private var explanation: some View {
        if case let .failed(problem) = self.run.state {
            let failures: [String] = self.run.failures
            if self.run.log.isEmpty {
                // It failed before Git printed anything.
                Text(problem.details)
                    .textSelection(.enabled)
            } else if !failures.isEmpty {
                ScrollView {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(failures.indices, id: \.self) { index in
                            Text(failures[index])
                        }
                    }
                    .font(.callout.monospaced())
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                }
                .frame(maxHeight: 180)
                .fixedSize(horizontal: false, vertical: true)
                .background(.red.opacity(0.12), in: .rect(cornerRadius: 10))
            }
        }
    }
}
