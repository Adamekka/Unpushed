//
//  FileDiff.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

nonisolated struct FileDiff: Equatable, Identifiable {
    enum Change: Equatable {
        case added
        case copied(from: String)
        case deleted
        case modified
        case renamed(from: String)
    }

    enum Content: Equatable {
        case binary
        /// Nothing but the name or the permissions changed, or the file is empty.
        case noLines
        case text([Hunk])
    }

    struct Hunk: Equatable, Identifiable {
        /// Position in the file's diff.
        let id: Int
        /// The code Git prints after the line numbers, usually the enclosing function.
        let context: String
        let lines: [Line]
    }

    struct Line: Equatable, Identifiable {
        enum Kind: Equatable {
            case added(newNumber: Int)
            case context(oldNumber: Int, newNumber: Int)
            case removed(oldNumber: Int)
        }

        /// Position in the file's diff.
        let id: Int
        let kind: Kind
        let text: String
    }

    /// Position in the commit. A path can appear twice when a file turns into a symbolic link.
    let id: Int
    let path: String
    let change: Change
    let content: Content
    let addedCount: Int
    let removedCount: Int
}
