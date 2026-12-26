//
//  T3Thread.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation

// MARK: - T3Thread

/// A conversation with an agent in T3 Code.
nonisolated struct T3Thread: Hashable, Identifiable {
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
    let project: T3Project
    let title: String
    /// The thread's page on T3 Code's website.
    let link: URL
    let status: Status
    let isSettled: Bool
    /// Whether the agent asked a question or for an approval.
    let isWaitingForInput: Bool

    /// The user's thread that hands out work to other threads. It goes on for days, so waiting for it would hold back
    /// its own commits and all finished work on top of them.
    private var isOrchestrator: Bool {
        self.title.localizedCaseInsensitiveContains("orchestrator")
    }

    /// Settling a thread also finishes one that failed or was stopped.
    var isFinished: Bool {
        guard !self.isOrchestrator else {
            return true
        }

        return switch self.status {
            case .cancelled, .failed, .idle, .interrupted, .rolledBack, .unknown:
                self.isSettled

            case .completed:
                !self.isWaitingForInput

            case .preparing, .queued, .running, .starting, .waiting:
                false
        }
    }

    /// Whether its agent can change commits right now. One that waits for something or was stopped can do so later.
    var isWorking: Bool {
        guard !self.isOrchestrator else {
            return false
        }

        return switch self.status {
            case .cancelled, .completed, .failed, .idle, .interrupted, .rolledBack, .waiting:
                false

            case .preparing, .queued, .running, .starting:
                // Also with an open question. Agents can go on without an answer, and T3 Code's command does not tell.
                true

            case .unknown:
                !self.isSettled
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

// MARK: DecodableWithConfiguration

/// In the type itself, this initializer would replace the one with all properties.
nonisolated extension T3Thread: DecodableWithConfiguration {
    /// T3 Code lists the threads of one project at a time, with only its id.
    init(from decoder: any Decoder, configuration project: T3Project) throws {
        let values: KeyedDecodingContainer<CodingKeys> = try decoder.container(keyedBy: CodingKeys.self)
        self.id = try values.decode(String.self, forKey: .id)
        self.project = project
        self.title = try values.decode(String.self, forKey: .title)
        self.link = try values.decode(URL.self, forKey: .link)
        self.status = try values.decode(Status.self, forKey: .status)
        self.isSettled = try values.decode(Bool.self, forKey: .isSettled)
        self.isWaitingForInput = try values.decode(Bool.self, forKey: .isWaitingForInput)
    }
}
