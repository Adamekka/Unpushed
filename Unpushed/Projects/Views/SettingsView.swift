//
//  SettingsView.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct SettingsView: View {
    @Environment(ProjectStore.self) private var store: ProjectStore
    /// Every project seen since the window opened. One that was just turned on is in no list of the store until it is
    /// read, and its row must not disappear meanwhile.
    @State private var shown: Set<Project.ID> = []

    var body: some View {
        let current: Set<Project.ID> = .init(self.store.projects.map(\.id)).union(
            // Deleted since it was turned off.
            self.store.disabled.filter { FileManager.default.fileExists(atPath: $0.path(percentEncoded: false)) },
        )

        // Without the environment of a terminal, a project that is turned on could not run its checks.
        let isReady: Bool = if case .ready = self.store.phase {
            true
        } else {
            false
        }

        Form {
            Section("Projects") {
                ForEach(self.shown.sorted { first, second in
                    first.lastPathComponent.localizedStandardCompare(second.lastPathComponent) == .orderedAscending
                }, id: \.self) { id in
                    Toggle(id.lastPathComponent, isOn: Binding {
                        !self.store.disabled.contains(id)
                    } set: { isEnabled in
                        self.store.setEnabled(isEnabled, id)
                    })
                    // A running push or release would continue where nobody sees it.
                    .disabled(!isReady || self.store.projects.contains { $0.id == id && $0.activity != .idle })
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 380, height: 560)
        .onChange(of: current, initial: true) { self.shown.formUnion(current) }
    }
}
