//
//  NSAttributedString.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import AppKit

extension NSAttributedString.Key {
    /// Core Text does not know the colors of AppKit.
    static let coreTextColor: Self = .init(kCTForegroundColorAttributeName as String)
}
