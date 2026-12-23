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
    let code: Code

    var body: some View {
        self.code
            .fixedSize()
            .onGeometryChange(for: CGFloat.self) { geometry in
                geometry.size.width - (geometry.bounds(of: .named("place"))?.width ?? 0)
            } action: { overflow in
                self.scroll.makeRoom(for: overflow)
            }
            .offset(x: -self.scroll.offset)
            .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
            .coordinateSpace(.named("place"))
            .clipped()
            // The hidden part lies over the other side. Without this, a click there would select it.
            .contentShape(.rect)
    }
}
