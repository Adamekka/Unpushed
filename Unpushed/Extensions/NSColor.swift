//
//  Color.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import SwiftUI

extension Color {
    /// The colors are written as `0xRRGGBB`.
    init(light: Int, dark: Int) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let color: Int = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(
                srgbRed: Double(color >> 16 & 0xFF) / 255,
                green: Double(color >> 8 & 0xFF) / 255,
                blue: Double(color & 0xFF) / 255,
                alpha: 1,
            )
        })
    }
}
