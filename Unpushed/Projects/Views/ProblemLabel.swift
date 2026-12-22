//
//  ProblemLabel.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

struct ProblemLabel: View {
    let problem: Problem

    var body: some View {
        Label("\(self.problem.title). Show why", systemImage: "exclamationmark.triangle.fill")
            .font(.caption)
            .foregroundStyle(.red)
    }
}
