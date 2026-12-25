//
//  RepositoryWatcher.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import CoreServices
import Foundation

/// Reports repositories whose commits, branches or index changed on disk.
final class RepositoryWatcher {
    /// macOS does not report changes to files. Without them the lists would stay as they are.
    struct Unavailable: Error {}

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
    init(directories: [URL], since start: EventID, onChange: @escaping (Set<URL>) -> Void) throws {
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
            { _, info, count, paths, flags, _ in
                // `kFSEventStreamCreateFlagUseCFTypes` makes the paths an array instead of C strings.
                // swiftlint:disable:next legacy_objc_type
                guard let info, let paths: [String] = unsafeBitCast(paths, to: NSArray.self) as? [String] else {
                    assertionFailure("The stream is created with a context and CFTypes paths.")
                    return
                }

                let watcher: RepositoryWatcher = Unmanaged.fromOpaque(info).takeUnretainedValue()
                let events: [(path: String, isIncomplete: Bool)] = zip(
                    paths,
                    UnsafeBufferPointer(start: flags, count: count),
                ).map { ($0, $1 & FSEventStreamEventFlags(kFSEventStreamEventFlagMustScanSubDirs) != 0) }
                // The stream delivers on the main queue, set below.
                MainActor.assumeIsolated { watcher.handle(events) }
            },
            &context,
            self.repositories.map(\.gitDirectory) as CFArray,
            start,
            1,
            FSEventStreamCreateFlags(kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents),
        )
        guard let stream: FSEventStreamRef = self.stream else {
            throw Unavailable()
        }

        FSEventStreamSetDispatchQueue(stream, .main)
        guard FSEventStreamStart(stream) else {
            throw Unavailable()
        }
    }

    isolated deinit {
        guard let stream: FSEventStreamRef = self.stream else {
            return
        }

        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }

    /// An incomplete event stands for all files below its path, because macOS had too many to report each one.
    private func handle(_ events: [(path: String, isIncomplete: Bool)]) {
        let changed: [URL] = self.repositories
            .filter { gitDirectory, _ in
                events.contains { path, isIncomplete in
                    if isIncomplete {
                        gitDirectory.hasPrefix(path) || path.hasPrefix(gitDirectory)
                    } else {
                        path.hasPrefix(gitDirectory) && Self.isListed(path.dropFirst(gitDirectory.count))
                    }
                }
            }
            .map(\.directory)
        if !changed.isEmpty {
            self.onChange(Set(changed))
        }
    }

    /// Whether the lists show what is in a file of `.git`.
    ///
    /// Other programs write there every few seconds without changing any of it. Git's file monitor does, and T3 Code
    /// saves the files after every answer of an agent. Reading a project takes about 20 Git processes.
    private static func isListed(_ file: Substring) -> Bool {
        // Git writes the new content to a lock file and then gives it the real name, which is an event of its own.
        guard !file.hasSuffix(".lock") else {
            return false
        }

        return ["HEAD", "config", "index", "packed-refs"].contains(file)
            || ["refs/heads/", "refs/remotes/", "reftable/"].contains { file.hasPrefix($0) }
            // What an agent's worktree has checked out.
            || file.hasPrefix("worktrees/") && file.hasSuffix("/HEAD")
    }
}
