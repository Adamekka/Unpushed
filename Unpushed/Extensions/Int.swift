//
//  Int.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

nonisolated extension Int {
    /// The number with its noun, such as "1 commit" or "3 commits".
    ///
    /// SwiftUI's automatic grammar reads "commit" as a verb and writes "1 commits".
    func counting(_ noun: String) -> String {
        self == 1 ? "1 \(noun)" : "\(self) \(noun)s"
    }
}
