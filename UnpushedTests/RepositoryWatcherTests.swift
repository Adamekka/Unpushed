//
//  RepositoryWatcherTests.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation
import Testing

struct RepositoryWatcherTests {
    /// File events report the path a symbolic link leads to.
    @Test(.timeLimit(.minutes(1)), arguments: [false, true])
    func `reports the repository that got a commit`(isBehindLink: Bool) async throws {
        let changed: TestRepository = try await .init(name: "PlantCare")
        let link: URL = changed.parent.url.appending(path: "Link", directoryHint: .isDirectory)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: changed.directory)
        let watched: URL = isBehindLink ? link : changed.directory
        let unchanged: TestRepository = try await .init(name: "Alarm")
        let stream: (stream: AsyncStream<Set<URL>>, continuation: AsyncStream<Set<URL>>.Continuation) = AsyncStream
            .makeStream()
        let watcher: RepositoryWatcher = .init(
            directories: [watched, unchanged.directory],
            since: RepositoryWatcher.latestEvent,
        ) { directories in
            stream.continuation.yield(directories)
        }

        // The first batches can still hold events from creating the repositories.
        try await changed.commit("first")
        var changes: AsyncStream<Set<URL>>.Iterator = stream.stream.makeAsyncIterator()
        while let batch: Set<URL> = await changes.next(), !batch.contains(watched) { /* Not there yet. */ }

        try await changed.commit("second")
        #expect(await changes.next() == [watched])
        // Events stop when the watcher is released.
        withExtendedLifetime(watcher) { /* Nothing else to do. */ }
    }
}
