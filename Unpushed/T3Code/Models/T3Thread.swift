//
//  T3Thread.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation

/// A conversation with an agent in T3 Code.
nonisolated struct T3Thread: Decodable, Hashable, Identifiable {
    enum Status: String, Decodable {
        case cancelled
        case completed
        case failed
        case idle
        case interrupted
        case preparing
        case queued
        case rolledBack = "rolled_back"
        case running
        case starting
        case unknown
        case waiting

        init(from decoder: any Decoder) throws {
            let text: String = try decoder.singleValueContainer().decode(String.self)
            // T3 Code updates almost daily. A status it adds counts as unfinished instead of hiding all threads.
            self = Self(rawValue: text) ?? .unknown
        }
    }

    private enum CodingKeys: String, CodingKey {
        case id = "threadId"
        case isSettled = "settled"
        case isWaitingForInput = "waitingForInput"
        case link
        case status
        case title
    }

    let id: String
    let title: String
    /// The thread's page on T3 Code's website.
    let link: URL
    let status: Status
    let isSettled: Bool
    /// Whether the agent asked a question or for an approval.
    let isWaitingForInput: Bool

    /// Settling a thread also finishes one that failed or was stopped.
    var isFinished: Bool {
        switch self.status {
            case .cancelled, .failed, .idle, .interrupted, .rolledBack, .unknown:
                self.isSettled

            case .completed:
                !self.isWaitingForInput

            case .preparing, .queued, .running, .starting, .waiting:
                false
        }
    }

    var statusText: String {
        if self.isWaitingForInput {
            return "Has a question"
        }

        return switch self.status {
            case .cancelled, .interrupted:
                "Stopped"

            case .completed:
                "Done"

            case .failed:
                "Failed"

            case .idle:
                "Idle"

            case .preparing, .queued, .running, .starting:
                "Running"

            case .rolledBack:
                "Rolled back"

            case .unknown:
                "Unknown status"

            case .waiting:
                "Waiting"
        }
    }
}
