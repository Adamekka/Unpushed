//
//  FileDiff.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation

nonisolated struct FileDiff: Equatable, Identifiable {
    enum Change: Equatable {
        case added
        case copied(from: String)
        case deleted
        case modified
        case renamed(from: String)
    }

    /// Whether the file became a program, such as a script that can be run. Git keeps no other permission.
    enum ExecutableChange {
        case added
        case none
        case removed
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

        /// The lines next to each other. Git lists removed lines before the ones that replace them.
        var rows: [Row] {
            var rows: [Row] = []
            var removed: [Line] = []
            var added: [Line] = []

            func addChanges() {
                for index in 0 ..< max(removed.count, added.count) {
                    rows.append(Row(
                        old: removed.indices.contains(index) ? removed[index] : nil,
                        new: added.indices.contains(index) ? added[index] : nil,
                    ))
                }
                removed = []
                added = []
            }

            for line in self.lines {
                switch line.kind {
                    case .added:
                        added.append(line)

                    case .context:
                        addChanges()
                        rows.append(Row(old: line, new: line))

                    case .removed:
                        if !added.isEmpty {
                            addChanges()
                        }
                        removed.append(line)
                }
            }
            addChanges()
            return rows
        }
    }

    /// A line before the commit and the one in its place after it. An unchanged line is both.
    struct Row: Equatable {
        /// `nil` when lines were added here.
        let old: Line?
        /// `nil` when lines were removed here.
        let new: Line?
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

        /// `nil` for a line the commit added.
        var oldNumber: Int? {
            switch self.kind {
                case .added:
                    nil

                case let .context(number, _), let .removed(number):
                    number
            }
        }

        /// `nil` for a line the commit removed.
        var newNumber: Int? {
            switch self.kind {
                case let .added(number), let .context(_, number):
                    number

                case .removed:
                    nil
            }
        }
    }

    /// Position in the commit. A path can appear twice when a file turns into a symbolic link.
    let id: Int
    let path: String
    let change: Change
    let executableChange: ExecutableChange
    let content: Content
    let addedCount: Int
    let removedCount: Int

    /// What happened to the file besides its changed lines.
    var notes: [String] {
        let change: String? = switch self.change {
            case .added:
                String(localized: "new")

            case let .copied(source):
                String(localized: "copied from \(source)")

            case .deleted:
                String(localized: "deleted")

            case .modified:
                nil

            case let .renamed(source):
                String(localized: "was \(source)")
        }
        let executableChange: String? = switch self.executableChange {
            case .added:
                String(localized: "now executable")

            case .none:
                nil

            case .removed:
                String(localized: "no longer executable")
        }
        return [change, executableChange].compactMap(\.self)
    }
}
