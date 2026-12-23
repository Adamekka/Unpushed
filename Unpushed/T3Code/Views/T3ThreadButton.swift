//
//  T3ThreadButton.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct T3ThreadButton: View {
    @Environment(ProjectStore.self) private var store: ProjectStore
    let thread: T3Thread

    var body: some View {
        Button {
            self.store.openInT3Code(self.thread)
        } label: {
            Label(self.thread.title, systemImage: "bubble.left.and.text.bubble.right")
                .lineLimit(1)
        }
        .buttonStyle(.link)
        .help("Open “\(self.thread.title)” in T3 Code")
    }
}
