//
//  Problem.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation

nonisolated struct Problem: Hashable, Identifiable {
    let id: UUID = .init()
    let title: String
    let details: String

    init(title: String, details: String) {
        self.title = title
        self.details = details
    }

    init(title: String, error: any Error) {
        self.title = title
        self.details = switch error {
            case let failure as GitFailure:
                #if DEBUG
                    failure.command + "\n\n" + failure.output
                #else
                    failure.output
                #endif

            case let failure as LoginShell.Unreadable:
                "\(failure.shell) did not start correctly.\n\n\(failure.output)"

            case let failure as T3Code.Failure:
                failure.output

            case is T3Code.NotRunning:
                "T3 Code is closed. Its threads can only be read while it is open."

            case let failure as T3Database.Failure:
                failure.reason

            case is ProcessRunner.TimedOut:
                "It took too long to answer."

            case is GitRepository.ChangedMeanwhile:
                "The commits changed after they were listed. Read the new ones, then try again."

            case let conflict as GitRepository.PullConflict:
                """
                Your commits and the ones on GitHub change the same lines in:
                \(conflict.files.joined(separator: "\n"))

                Nothing was changed. Rebase the commits yourself or ask an agent in T3 Code.
                """

            case is GitRepository.ProdChangedMeanwhile:
                "Prod changed after the commits were listed. Release again to see the new list."

            case is GitRepository.TooLarge:
                "This commit is too large to show here."

            case let failure as DiffParser.Malformed:
                "Git printed a line the app cannot read:\n\(failure.line)"

            default:
                error.localizedDescription
        }
    }
}
