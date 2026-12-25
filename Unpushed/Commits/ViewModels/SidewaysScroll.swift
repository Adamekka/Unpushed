//
//  SidewaysScroll.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

/// Moves the code of a commit sideways while long lines do not wrap. Everything else stays in place.
@Observable
final class SidewaysScroll {
    /// How much of the page is visible at once. 0 until the page is on screen, which is before its lines are loaded.
    var pageWidth: CGFloat = 0
    /// How far the code is scrolled.
    var offset: CGFloat = 0
    /// How much of the longest line shown so far does not fit next to the other side.
    private(set) var overflow: CGFloat = 0

    /// Lines only have a width once they are on screen, so the range grows while the user scrolls down.
    func makeRoom(for overflow: CGFloat) {
        // Every change lays out the whole diff again.
        if overflow > self.overflow {
            self.overflow = overflow
        }
    }
}
