//
//  CommitRow.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct CommitRow: View {
    let commit: Commit
    /// Shown where commits of several projects are mixed.
    let projectName: String?

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if let projectName: String = self.projectName {
                Text(projectName)
                    .fontWeight(.medium)
                    .fixedSize()
            }
            Text(self.commit.subject)
                .lineLimit(1)
                .help(self.commit.subject)
            Spacer(minLength: 8)
            AgeText(date: self.commit.date)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize()
        }
    }
}
