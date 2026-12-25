//
//  FetchStatusBar.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct FetchStatusBar: View {
    @Environment(ProjectStore.self) private var store: ProjectStore
    @State private var areProblemsShown: Bool = false

    var body: some View {
        HStack(spacing: 6) {
            switch self.store.fetchState {
                case let .failed(problems):
                    Button {
                        self.areProblemsShown = true
                    } label: {
                        Label(
                            "\(problems.count.counting("project")) not checked",
                            systemImage: "exclamationmark.triangle.fill",
                        )
                        .foregroundStyle(.orange)
                    }
                    .buttonStyle(.plain)
                    .popover(isPresented: self.$areProblemsShown) {
                        ScrollView {
                            VStack(alignment: .leading, spacing: 16) {
                                // Two clones of one repository can fail with the same problem.
                                ForEach(problems.enumerated(), id: \.offset) { _, problem in
                                    ProblemView(problem: problem)
                                }
                            }
                            .padding()
                        }
                        .frame(width: 460)
                        .frame(maxHeight: 420)
                    }

                case let .fetched(date):
                    HStack(spacing: 4) {
                        Text("Checked GitHub")
                        AgeText(date: date)
                    }

                case .fetching:
                    ProgressView()
                        .controlSize(.mini)
                    Text("Checking GitHub")

                case .notFetched:
                    EmptyView()
            }
            Spacer()
            Button("Refresh", systemImage: "arrow.clockwise") {
                Task {
                    await self.store.refreshEverything()
                }
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Look for new projects and commits")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
    }
}
