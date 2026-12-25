//
//  ProblemLabel.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

/// What failed and why, for a list.
struct ProblemLabel<More: View>: View {
    let problem: Problem
    /// Leads to everything that was printed.
    @ContentBuilder let more: More

    var body: some View {
        Label {
            VStack(alignment: .leading, spacing: 2) {
                Text(self.problem.title)
                    .foregroundStyle(.red)
                Text(self.problem.reason)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
                self.more
                    .buttonStyle(.link)
            }
            // A sidebar allows its texts only one line.
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.red)
        }
        .font(.caption)
    }
}
