//
//  TestDirectory.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation

/// A temporary folder that stands in for `~/Coding`.
final class TestDirectory {
    let url: URL

    init() throws {
        let url: URL = .temporaryDirectory.appending(path: "UnpushedTests-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        // The temporary directory is behind a symbolic link, and file events report the path it leads to.
        let path: String? = try url.resourceValues(forKeys: [.canonicalPathKey]).canonicalPath
        self.url = path.map { URL(filePath: $0, directoryHint: .isDirectory) } ?? url
    }

    deinit {
        try? FileManager.default.removeItem(at: self.url)
    }
}
