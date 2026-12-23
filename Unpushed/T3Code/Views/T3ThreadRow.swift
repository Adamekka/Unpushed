//
//  T3ThreadRow.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

/// A thread that made commits, what it does now, and its own project when that is another one.
struct T3ThreadRow: View {
    let thread: T3Thread
    /// Where the commits are.
    let project: Project

    var body: some View {
        HStack(spacing: 6) {
            T3ThreadButton(thread: self.thread)
            Text(
                self.thread.project.directory == self.project.id
                    ? self.thread.statusText
                    : "\(self.thread.project.name), \(self.thread.statusText)",
            )
            .foregroundStyle(.secondary)
            .fixedSize()
        }
    }
}
