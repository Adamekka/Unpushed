//
//  ReleaseButton.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct ReleaseButton: View {
    @Environment(ProjectStore.self) private var store: ProjectStore
    let project: Project
    let environments: Environments.Pair

    var body: some View {
        switch self.project.activity {
            case .finishing:
                ProgressView()
                    .controlSize(.small)

            case .idle:
                switch self.environments.state {
                    case .blocked, .upToDate:
                        EmptyView()

                    case .ready:
                        Button("Release…") { self.store.prepareRelease(of: self.project) }
                            .buttonStyle(.borderedProminent)
                            .disabled(self.store.isPreparingRelease)
                }

            case .preparingRelease, .pulling, .pushing, .releasing:
                HStack {
                    ProgressView()
                        .controlSize(.small)
                    Button("Stop") { self.store.stop(self.project) }
                }
        }
    }
}
