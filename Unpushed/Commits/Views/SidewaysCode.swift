//
//  SidewaysCode.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

/// A line of code that does not wrap and moves with the sideways scrolling, in a place that does not move.
///
/// A view of its own, because reading the position in the row would build and draw its colored text again at every
/// step.
struct SidewaysCode<Code: View>: View {
    let scroll: SidewaysScroll
    let codeWidth: CGFloat
    /// The width of the place.
    let width: CGFloat
    @ContentBuilder let code: Code

    var body: some View {
        self.code
            .offset(x: -self.scroll.offset)
            .frame(width: self.width, alignment: .leading)
            .clipped()
            // The hidden part lies over the other side. Without this, a click there would select it.
            .contentShape(.rect)
            .onChange(of: self.codeWidth - self.width, initial: true) { _, overflow in
                self.scroll.makeRoom(for: overflow)
            }
    }
}
