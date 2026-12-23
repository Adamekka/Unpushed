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
            title: title,
            link: URL(filePath: "/threads/env/thread"),
            status: status,
            isSettled: isSettled,
            isWaitingForInput: false,
        )
    }
}
