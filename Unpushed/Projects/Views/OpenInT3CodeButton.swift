//
//  OpenInT3CodeButton.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct OpenInT3CodeButton: View {
    @Environment(ProjectStore.self) private var store: ProjectStore
    let project: Project

    var body: some View {
        Button("Open in T3") { self.store.openInT3Code(self.project) }
            .help("Open \(self.project.name) in T3 Code")
    }
}
