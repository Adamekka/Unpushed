//
//  ContentView.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct ContentView: View {
    @Environment(ProjectStore.self) private var store: ProjectStore

    var body: some View {
        @Bindable var store: ProjectStore = self.store

        NavigationSplitView {
            Group {
                switch self.store.phase {
                    case let .failed(problem):
                        VStack(spacing: 12) {
                            ProblemView(problem: problem)
                            Button("Try Again") {
                                Task {
                                    await self.store.start()
                                }
                            }
                        }
                        .padding()

                    case .ready:
                        ProjectList(selection: $store.selection)

                    case .starting:
                        ProgressView()
                }
            }
            .navigationSplitViewColumnWidth(min: 400, ideal: 440, max: 700)
        } detail: {
            NavigationStack {
                switch self.store.selection {
                    case let .commit(commit, project, _):
                        CommitView(commit: commit, projectID: project)

                    case .environments:
                        EnvironmentsView()

                    case .libraryBranches:
                        LibraryBranchesView()

                    case let .push(run):
                        PushView(run: run)

                    case nil:
                        Text("No commit selected")
                            .foregroundStyle(.secondary)
                }
            }
            // A commit opened from the staging view belongs to that view only.
            .id(self.store.selection)
        }
        .sheet(item: $store.releaseCandidate) { candidate in
            ReleaseSheet(candidate: candidate)
        }
        .alert(
            "Could not open T3 Code",
            isPresented: Binding { store.t3CodeProblem != nil } set: { isShown in
                if !isShown {
                    store.t3CodeProblem = nil
                }
            },
            presenting: store.t3CodeProblem,
        ) { _ in
            Button("OK") { /* Closing the alert is all it does. */ }
        } message: { problem in
            Text(problem.details)
        }
        .onChange(of: self.store.pushRuns.values.count { $0.isFailed }) { before, after in
            // Checks can take minutes, so the user is often in another app when one fails. In this app it does nothing.
            if after > before {
                NSApplication.shared.requestUserAttention(.informationalRequest)
            }
        }
        .task { await self.store.run() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            Task {
                await self.store.refreshAfterActivation()
            }
        }
    }
}
