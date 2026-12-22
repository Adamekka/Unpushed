//
//  Commit.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation

nonisolated struct Commit: Hashable, Identifiable {
    /// The full SHA.
    let id: String
    let author: String
    let date: Date
    let subject: String

    var shortID: String {
        String(self.id.prefix(8))
    }
}
