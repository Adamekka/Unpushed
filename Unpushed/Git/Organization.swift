//
//  Organization.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation

/// The one GitHub organization this app is for.
nonisolated enum Organization {
    static let name: String = "RiviaCorp"
    /// Shared packages that agents extend on a branch before the projects using it are pushed.
    static let libraries: [String] = ["BackendUtils", "CoreUtils"]
    static let codeDirectory: URL = .homeDirectory.appending(path: "Coding", directoryHint: .isDirectory)

    /// The repository's name on GitHub, or `nil` when the remote belongs to someone else.
    static func repositoryName(ofRemote url: String) -> String? {
        url.trimmingCharacters(in: .whitespacesAndNewlines)
            .wholeMatch(of: /(?i).*github\.com[\/:]riviacorp\/([^\/]+?)(?:\.git)?\/?/)
            .map { String($0.output.1) }
    }

    static func page(ofRepository repository: String) -> URL {
        URL(string: "https://github.com")!.appending(components: self.name, repository)
    }
}
