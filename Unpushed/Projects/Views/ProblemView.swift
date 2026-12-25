//
//  ProblemView.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct ProblemView: View {
    let problem: Problem

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label(self.problem.title, systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(.red)
            Text(self.problem.details)
                .font(.callout.monospaced())
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        // A popover inherits the one line that a sidebar allows its texts.
        .lineLimit(nil)
    }
}
