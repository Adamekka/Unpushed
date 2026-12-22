//
//  ProblemButton.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

/// The title of a problem, which opens what Git or a hook printed.
struct ProblemButton: View {
    let problem: Problem
    @State private var areDetailsShown: Bool = false

    var body: some View {
        Button {
            self.areDetailsShown = true
        } label: {
            ProblemLabel(problem: self.problem)
        }
        .buttonStyle(.plain)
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
