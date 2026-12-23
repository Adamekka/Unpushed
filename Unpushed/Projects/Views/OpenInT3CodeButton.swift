//
//  OpenInT3CodeButton.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

/// Opens the thread that made something, or a new one when no thread did.
struct OpenInT3CodeButton: View {
    @Environment(ProjectStore.self) private var store: ProjectStore
    let project: Project
    let threads: [T3Thread]

    var body: some View {
        switch self.threads.count {
            case 0:
                Button("New T3 Thread") { self.store.openInT3Code(self.project) }
                    .help("Start a thread in \(self.project.name)")

            case 1:
                Button("Open in T3") { self.store.openInT3Code(self.threads[0]) }
                    .help("Open “\(self.threads[0].title)” in T3 Code")

            default:
                Menu("Open in T3") {
                    ForEach(self.threads) { thread in
                        Button(thread.title) { self.store.openInT3Code(thread) }
                    }
                }
        }
    }
}
