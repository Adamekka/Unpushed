//
//  UnpushedApp.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

@main
struct UnpushedApp: App {
    @State private var store: ProjectStore = .init()

    var body: some Scene {
        Window("Unpushed", id: "main") {
            ContentView()
                .environment(self.store)
        }
        .defaultSize(width: 1180, height: 820)
        .commands {
            // Has the Find commands of the log.
            TextEditingCommands()
            CommandGroup(after: .toolbar) {
                Button("Refresh") {
                    Task {
                        await self.store.refreshEverything()
                    }
                }
                .keyboardShortcut("r")
            }
        }

        Settings {
            SettingsView()
                .environment(self.store)
        }
    }
}
