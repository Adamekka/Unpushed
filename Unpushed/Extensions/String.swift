//
//  String.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation

nonisolated extension String {
    /// Reads text from Git, replacing bytes that are not UTF-8.
    ///
    /// Diffs can contain files in any encoding, and showing one odd character is better than showing no diff.
    init(gitOutput: some Collection<UInt8>) {
        self.init(decoding: gitOutput, as: UTF8.self)
    }

    /// The text without the codes a terminal reads as colors. Lefthook prints some even when nothing shows colors.
    var withoutTerminalStyles: String {
        self.replacing(/\u{1B}\[[0-9;]*m/, with: "")
    }

    /// A part of the text, counted like AppKit counts characters.
    func utf16Slice(_ range: Range<Int>) -> String {
        // Half of an emoji becomes a replacement character.
        range == 0 ..< self.utf16.count
            ? self
            : String(decoding: self.utf16.dropFirst(range.lowerBound).prefix(range.count), as: UTF16.self)
    }
}
