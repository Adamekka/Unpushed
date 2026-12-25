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
        try await changed.commit("first")
        let link: URL = changed.parent.url.appending(path: "Link", directoryHint: .isDirectory)
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: changed.directory)
        let watched: URL = isBehindLink ? link : changed.directory
        let unchanged: TestRepository = try await .init(name: "Alarm")
        var markers: [TestRepository] = []
        for index in 1 ... 4 {
            try await markers.append(.init(name: "Marker\(index)"))
        }
        var reported: Set<URL> = []
        let watcher: RepositoryWatcher = try .init(
            directories: [watched, unchanged.directory] + markers.map(\.directory),
            since: RepositoryWatcher.latestEvent,
        ) { reported.formUnion($0) }

        func wait(for directory: URL) async throws {
            while !reported.contains(directory) {
                try await Task.sleep(for: .milliseconds(20))
            }
        }

        // Events arrive in order. After one from a repository that nothing else changes, all earlier ones are there.
        // Each marker works only once, because macOS can report the same change again a moment later.
        func waitForEarlierEvents() async throws {
            let marker: TestRepository = markers.removeLast()
            reported.remove(marker.directory)
            try await marker.commit("marker")
            try await wait(for: marker.directory)
        }

        // The first events can still be from creating the repositories.
        try await waitForEarlierEvents()
        try await waitForEarlierEvents()

        // What Git's file monitor and T3 Code write all the time.
        reported = []
        let gitDirectory: URL = changed.directory.appending(path: ".git")
        let cookies: URL = gitDirectory.appending(path: "fsmonitor--daemon/cookies")
        try FileManager.default.createDirectory(at: cookies, withIntermediateDirectories: true)
        try Data().write(to: cookies.appending(path: "1"))
        try Data().write(to: gitDirectory.appending(path: "t3-checkpoint-index"))
        try await changed.run("update-ref", "refs/t3/checkpoint", "HEAD")
        try await waitForEarlierEvents()
        #expect(!reported.contains(watched))

        try await changed.commit("second")
        try await waitForEarlierEvents()
        #expect(reported.contains(watched))
        #expect(!reported.contains(unchanged.directory))

        // Events stop when the watcher is released.
        withExtendedLifetime(watcher) { /* Nothing else to do. */ }
    }
}
