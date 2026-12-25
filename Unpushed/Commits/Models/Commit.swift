//
//  Commit.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation

nonisolated struct Commit: Hashable, Identifiable {
    /// The full SHA.
    let id: String
    /// The clone it was read from, which tells whose agent made it.
    let repository: URL
    let author: String
    /// When its changes were first committed. Amending and rebasing keep it.
    let authorDate: Date
    let date: Date
    let subject: String

    var shortID: String {
        String(self.id.prefix(8))
    }
}
