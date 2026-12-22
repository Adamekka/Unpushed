//
//  GitFailure.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation

nonisolated struct GitFailure: Error {
    let command: String
    let output: String

    /// Whether trying again fails until someone changes something, such as the access to a repository.
    ///
    /// Networks fail in too many ways to list, so anything unknown counts as temporary.
    var isPermanent: Bool {
        [
            "Authentication failed",
            "could not read Username",
            "does not appear to be a git repository",
            "Permission denied (publickey",
            "Repository not found",
            "The requested URL returned error: 401",
            "The requested URL returned error: 403",
        ].contains { self.output.localizedCaseInsensitiveContains($0) }
    }
}
