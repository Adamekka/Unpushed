//
//  SyntaxToken.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

/// A part of a line that has one color.
nonisolated struct SyntaxToken: Equatable {
    enum Kind: CaseIterable {
        case attribute
        case comment
        /// The name of a setting, such as in JSON.
        case key
        case keyword
        case number
        case plain
        case string
        case type
    }

    let text: String
    let kind: Kind
}
