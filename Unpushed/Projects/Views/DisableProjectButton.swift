//
//  DisableProjectButton.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct DisableProjectButton: View {
    @Environment(ProjectStore.self) private var store: ProjectStore
    let project: Project

    var body: some View {
        Button("Disable Project") { self.store.setEnabled(false, self.project.id) }
            // A running push or release would continue where nobody sees it.
            .disabled(self.project.activity != .idle)
    }
}
