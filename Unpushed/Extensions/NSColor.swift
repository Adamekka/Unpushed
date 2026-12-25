//
//  NSColor.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import AppKit

extension NSColor {
    /// The colors are written as `0xRRGGBB`.
    convenience init(light: Int, dark: Int) {
        self.init(name: nil) { appearance in
            let color: Int = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(
                srgbRed: Double(color >> 16 & 0xFF) / 255,
                green: Double(color >> 8 & 0xFF) / 255,
                blue: Double(color & 0xFF) / 255,
                alpha: 1,
            )
        }
    }
}
