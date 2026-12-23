//
//  T3Project.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation

/// A folder whose threads T3 Code keeps together. Its agents can also make commits in other projects.
nonisolated struct T3Project: Hashable {
    let id: String
    let name: String
    let directory: URL
}
