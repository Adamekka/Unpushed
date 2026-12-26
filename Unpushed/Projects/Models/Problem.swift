//
//  Problem.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation

nonisolated struct Problem: Hashable {
    /// Hooks can print thousands of lines.
    private static let reasonLineCount: Int = 5
    /// A compiler can print a whole command in one line.
    private static let longestReasonLine: Int = 300

    let title: String
    /// Everything that is known.
    let details: String
    /// Why it failed, short enough for a list.
    let reason: String

    init(title: String, details: String, reason: String) {
        self.title = title
        self.details = details
        self.reason = reason
    }

    /// For a text of the app itself, which is short.
    init(title: String, details: String) {
        self.init(title: title, details: details, reason: details)
    }

    init(title: String, error: any Error) {
        switch error {
            case let failure as GitFailure:
                #if DEBUG
                    let details: String = failure.command + "\n\n" + failure.output
                #else
                    let details: String = failure.output
                #endif
                self.init(title: title, details: details, reason: Self.reason(in: failure.output))

            case let failure as LoginShell.Unreadable:
                self.init(
                    title: title,
                    details: "\(failure.shell) did not start correctly.\n\n\(failure.output)",
                    reason: Self.reason(in: failure.output),
                )

            case let failure as T3Code.Failure:
                self.init(title: title, details: failure.output, reason: Self.reason(in: failure.output))

            case is T3Code.NotRunning:
                self.init(title: title, details: "Threads can only be read while T3 Code is open.")

            case let failure as T3Database.Failure:
                self.init(title: title, details: failure.reason)

            case is ProcessRunner.TimedOut:
                self.init(title: title, details: "It took too long to answer.")

            case is GitRepository.ChangedMeanwhile:
                self.init(
                    title: title,
                    details: "The commits changed after they were listed. Read the new ones, then try again.",
                )

            case let conflict as GitRepository.PullConflict:
                self.init(title: title, files: conflict.files) { files in
                    """
                    Your commits and the ones on GitHub change the same lines in:
                    \(files)

                    Nothing was changed. Rebase the commits yourself or ask an agent in T3 Code.
                    """
                }

            case let refusal as GitRepository.UnpushedMerge:
                self.init(
                    title: title,
                    details: """
                        One of your commits is a merge, and a pull could lose some of its changes:
                        \(refusal.subject)

                        Nothing was changed. Ask an agent in T3 Code to put your commits on top of the ones on GitHub.
                        """,
                )

            case let refusal as GitRepository.WouldOverwriteChanges:
                self.init(title: title, files: refusal.files) { files in
                    """
                    The pull would overwrite uncommitted changes in:
                    \(files)

                    Commit, stash or move them away, then pull again.
                    """
                }

            case let failure as GitRepository.UnfinishedRebase:
                self.init(
                    title: title,
                    details: """
                        The pull stopped halfway, and Git could not undo it:
                        \(failure.output)

                        Ask an agent in T3 Code, or run `git rebase --abort` in the project. That discards edits made \
                        since the pull started.
                        """,
                )

            case is GitRepository.UncommittedChanges:
                self.init(
                    title: title,
                    details: "Some files have uncommitted changes. Commit or stash them, then pull again.",
                )

            case is GitRepository.ProdChangedMeanwhile:
                self.init(
                    title: title,
                    details: "Prod changed after the commits were listed. Release again to see the new list.",
                )

            case is RepositoryWatcher.Unavailable:
                self.init(
                    title: title,
                    details: "macOS does not tell the app when projects change. Restart the Mac if this stays.",
                )

            case is GitRepository.TooLarge:
                self.init(title: title, details: "This commit is too large to show here.")

            case let failure as DiffParser.Malformed:
                self.init(title: title, details: "Git printed a line the app cannot read:\n\(failure.line)")

            default:
                self.init(title: title, details: error.localizedDescription)
        }
    }

    /// For a text that names files, which can be hundreds.
    private init(title: String, files: [String], text: (String) -> String) {
        let hiddenCount: Int = files.count - Self.reasonLineCount
        let shown: [String] = hiddenCount > 0
            ? files.prefix(Self.reasonLineCount) + ["and \(hiddenCount) more"]
            : files
        self.init(
            title: title,
            details: text(files.joined(separator: "\n")),
            reason: text(shown.joined(separator: "\n")),
        )
    }

    /// The most useful lines of what a command printed.
    private static func reason(in output: String) -> String {
        let lines: [String] = output
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard lines.count > self.reasonLineCount || lines.contains(where: { $0.count > self.longestReasonLine }) else {
            return output
        }

        let failures: [String] = lines.filter(PushRun.isFailure)
        // Most commands end with the reason.
        let useful: ArraySlice<String> = failures.isEmpty
            ? lines.suffix(self.reasonLineCount)
            : failures.prefix(self.reasonLineCount)
        return useful
            .lazy
            .map { $0.count > self.longestReasonLine ? $0.prefix(self.longestReasonLine) + "…" : $0 }
            .joined(separator: "\n")
    }
}
