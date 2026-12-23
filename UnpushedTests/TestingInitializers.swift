//
//  TestingInitializers.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation

nonisolated extension T3Thread {
    init(testing title: String, _ status: Status, isSettled: Bool) {
        self.init(
            id: title,
            project: T3Project(id: "app", name: "App", directory: URL(filePath: "/App", directoryHint: .isDirectory)),
            title: title,
            link: URL(filePath: "/threads/env/thread"),
            status: status,
            isSettled: isSettled,
            isWaitingForInput: false,
        )
    }
}
