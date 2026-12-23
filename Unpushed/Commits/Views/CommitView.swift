//
//  CommitView.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct CommitView: View {
    private enum Content {
        case failed(Problem)
        case loaded(CommitDetails)
        case loading
    }

    private enum Threads {
        case failed(Problem)
        case found([T3Thread])
        case loading
    }

    @Environment(ProjectStore.self) private var store: ProjectStore
    let commit: Commit
    let projectID: Project.ID
    @State private var content: Content = .loading
    @State private var threads: Threads = .loading
    /// Whether the commit was unpushed when it was opened.
    @State private var wasWaiting: Bool = false
    @State private var scroll: SidewaysScroll = .init()
    @AppStorage("wrapsLines") private var wrapsLines: Bool = true

    var body: some View {
        // Changing the directions while the view is open would put it under the sidebar. When lines wrap, there is
        // nothing to scroll to at the side.
        ScrollView([.horizontal, .vertical]) {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: .sectionHeaders) {
                self.header
                    .padding()
                switch self.content {
                    case let .failed(problem):
                        ProblemView(problem: problem)
                            .padding()

                    case let .loaded(details):
                        ForEach(details.files) { file in
                            FileDiffView(
                                file: file,
                                colors: details.colors[file.id],
                                wrapsLines: self.wrapsLines,
                                scroll: self.scroll,
                            )
                        }

                    case .loading:
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding()
                }
            }
            .modifier(PinnedSideways(wrapsLines: self.wrapsLines, scroll: self.scroll))
        }
        .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
        .onScrollGeometryChange(for: CGFloat.self) { geometry in
            geometry.contentOffset.x + geometry.contentInsets.leading
        } action: { _, offset in
            self.scroll.offset = offset
        }
        .background(.background)
        .navigationTitle(self.projectID.lastPathComponent)
        .navigationSubtitle(self.commit.shortID)
        .toolbar {
            Toggle("Word Wrap", isOn: self.$wrapsLines)
            if let project: Project = self.project {
                switch self.threads {
                    case .failed:
                        OpenInT3CodeButton(project: project, threads: [])

                    case let .found(threads):
                        OpenInT3CodeButton(project: project, threads: threads)

                    case .loading:
                        ProgressView()
                            .controlSize(.small)
                }
            }
        }
        .task(id: self.commit.id) { await self.load() }
        .task(id: self.listedThreads) { await self.loadThreads() }
    }

    private var project: Project? {
        self.store.projects.first { $0.id == self.projectID }
    }

    /// The threads of an unpushed commit with their current status. `nil` for all other commits.
    private var listedThreads: [T3Thread]? {
        [self.project?.finishedWork, self.project?.workInProgress]
            .compactMap { $0?.parts.first { $0.commits.contains(self.commit) }?.threads }
            .first
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(self.commit.subject)
                .font(.title3.weight(.semibold))
            if case let .loaded(details) = self.content, !details.body.isEmpty {
                Text(details.body)
                    .foregroundStyle(.secondary)
            }
            if
                self.wasWaiting, let snapshot: ProjectSnapshot = self.project?.snapshot,
                !snapshot.waiting.contains(self.commit)
            {
                if snapshot.settled.contains(self.commit) {
                    Label("Pushed", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    // An agent can amend a commit while it is being read, and Push then sends the new one.
                    Label("Replaced or moved since you opened it", systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }
            switch self.threads {
                case let .failed(problem):
                    ProblemButton(problem: problem)

                case let .found(threads):
                    ForEach(threads) { thread in
                        T3ThreadButton(thread: thread)
                    }

                case .loading:
                    EmptyView()
            }
            HStack(spacing: 12) {
                Text(self.commit.author)
                Text(self.commit.date, format: .dateTime.day().month().hour().minute())
                Text(self.commit.shortID)
                    .monospaced()
                if case let .loaded(details) = self.content {
                    Spacer()
                    Text("\(details.files.count.counting("file"))")
                    ChangeCounts(
                        added: details.files.reduce(0) { $0 + $1.addedCount },
                        removed: details.files.reduce(0) { $0 + $1.removedCount },
                    )
                }
            }
            .font(.callout)
            .foregroundStyle(.secondary)
        }
        .textSelection(.enabled)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func loadThreads() async {
        if let listed: [T3Thread] = self.listedThreads {
            self.threads = .found(listed)
            return
        }

        do {
            self.threads = try await .found(self.store.threads(thatMade: self.commit))
        } catch is CancellationError {
            // Another commit was selected.
        } catch {
            self.threads = .failed(Problem(title: "Could not find the thread of this commit", error: error))
        }
    }

    private func load() async {
        guard let project: Project = self.project else {
            return
        }

        if project.snapshot?.waiting.contains(self.commit) == true {
            self.wasWaiting = true
        }
        self.content = .loading
        do {
            self.content = try await .loaded(project.repository.details(of: self.commit))
        } catch is CancellationError {
            // Another commit was selected.
        } catch {
            self.content = .failed(Problem(title: "Could not show this commit", error: error))
        }
    }
}
