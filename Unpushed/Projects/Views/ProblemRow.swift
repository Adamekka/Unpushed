//
//  ProblemRow.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

/// What failed and why. A button shows everything that was printed when that is more.
struct ProblemRow: View {
    let problem: Problem
    @State private var areDetailsShown: Bool = false

    var body: some View {
        ProblemLabel(problem: self.problem) {
            if self.problem.reason != self.problem.details {
                Button("Show All") { self.areDetailsShown = true }
                    .popover(isPresented: self.$areDetailsShown) {
                        ScrollView {
                            ProblemView(problem: self.problem)
                                .padding()
                        }
                        // The reason a test hook failed is at the end of its output.
                        .defaultScrollAnchor(.bottom)
                        .frame(width: 560)
                        .frame(maxHeight: 460)
                    }
            }
        }
    }
}
