//
//  RepositoryWatcher.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import CoreServices
import Foundation

/// Reports repositories whose commits, branches or index changed on disk.
final class RepositoryWatcher {
    /// File events have increasing numbers.
    typealias EventID = UInt64

    /// The newest file event on this Mac.
    static var latestEvent: EventID {
        // Apple spells this with "Id".
        // swiftformat:disable:next acronyms
        FSEventsGetCurrentEventId()
    }

    private let onChange: (Set<URL>) -> Void
    /// Watched `.git` paths, each with a trailing slash, and the repository they belong to. A clone and a symbolic link
    /// to it share one path.
    private let repositories: [(gitDirectory: String, directory: URL)]
    private var stream: FSEventStreamRef? = nil

    /// Also reports what changed between `start` and now.
    init(directories: [URL], since start: EventID, onChange: @escaping (Set<URL>) -> Void) {
        self.onChange = onChange
        // Watching only `.git` skips the constant file activity of builds in the working trees.
        self.repositories = directories.map { directory in
            let gitDirectory: URL = directory.appending(path: ".git")
            // Events report the path that symbolic links lead to. Only a clone deleted a moment ago has none.
            let path: String? = try? gitDirectory.resourceValues(forKeys: [.canonicalPathKey]).canonicalPath
            return ((path ?? gitDirectory.path(percentEncoded: false)) + "/", directory)
        }
        guard !directories.isEmpty else {
            return
        }

        var context: FSEventStreamContext = .init()
        context.info = Unmanaged.passUnretained(self).toOpaque()
        self.stream = FSEventStreamCreate(
            nil,
            { _, info, _, paths, _, _ in
                // `kFSEventStreamCreateFlagUseCFTypes` makes the paths an array instead of C strings.
                // swiftlint:disable:next legacy_objc_type
                guard let info, let paths: [String] = unsafeBitCast(paths, to: NSArray.self) as? [String] else {
                    assertionFailure("The stream is created with a context and CFTypes paths.")
                    return
                }

                let watcher: RepositoryWatcher = Unmanaged.fromOpaque(info).takeUnretainedValue()
                // The stream delivers on the main queue, set below.
                MainActor.assumeIsolated { watcher.handle(paths) }
            },
            &context,
            self.repositories.map(\.gitDirectory) as CFArray,
            start,
            1,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes),
        )
        guard let stream: FSEventStreamRef = self.stream else {
            assertionFailure("FSEvents accepts any list of existing directories.")
            return
        }

        FSEventStreamSetDispatchQueue(stream, .main)
        FSEventStreamStart(stream)
    }

    isolated deinit {
        guard let stream: FSEventStreamRef = self.stream else {
            return
        }

        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }

    private func handle(_ paths: [String]) {
        let changed: [URL] = self.repositories
            .filter { gitDirectory, _ in
                // New objects are always followed by a reference or index change, which is what matters here.
                paths.contains { $0.hasPrefix(gitDirectory) && !$0.hasPrefix(gitDirectory + "objects/") }
            }
            .map(\.directory)
        if !changed.isEmpty {
            self.onChange(Set(changed))
        }
    }
}
