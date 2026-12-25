//
//  ProblemTests.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Testing

struct ProblemTests {
    @Test
    func `shows everything Git says when it is short`() {
        let output: String = """
            ERROR: Repository not found.
            fatal: Could not read from remote repository.

            Please make sure you have the correct access rights
            and the repository exists.
            """
        let problem: Problem = .init(title: "Could not check", error: GitFailure(command: "git fetch", output: output))
        #expect(problem.reason == output)
    }

    @Test
    func `shows only the lines of a long output that say what went wrong`() {
        let lines: [String] = (1 ... 2000).map { "Test \($0) passed" }
        func reason(_ output: [String]) -> String {
            Problem(
                title: "Could not push",
                error: GitFailure(command: "git push", output: output.joined(separator: "\n")),
            ).reason
        }

        let failure: String = "File.swift:1:2: error: Cannot find 'x' in scope"
        #expect(reason(lines + [failure] + lines) == failure)
        #expect(reason(lines + [
            "To github.com:RiviaCorp/PlantCare.git",
            " ! [rejected]        main -> main (fetch first)",
            "error: failed to push some refs to 'github.com:RiviaCorp/PlantCare.git'",
            "hint: Updates were rejected because the remote contains work that you do not",
        ]) == "! [rejected]        main -> main (fetch first)")
        // Nothing in it looks like an error.
        #expect(reason(lines) == lines.suffix(5).joined(separator: "\n"))
        #expect(reason(Array(repeating: failure, count: 20)).split(separator: "\n").count == 5)
        #expect(reason(lines + ["error: " + String(repeating: "x", count: 5000)]).count == 301)
    }

    @Test(arguments: [1, 5, 6, 20])
    func `names the first files and counts the others`(count: Int) {
        let files: [String] = (1 ... count).map { "File\($0).swift" }
        for error: any Error in [
            GitRepository.PullConflict(files: files),
            GitRepository.WouldLoseMergeChanges(files: files),
            GitRepository.WouldOverwriteChanges(files: files),
        ] {
            let problem: Problem = .init(title: "Could not pull", error: error)
            let named: [Substring] = problem.reason.split(separator: "\n").filter { $0.hasSuffix(".swift") }
            #expect(named.map(String.init) == Array(files.prefix(5)))
            #expect(problem.reason.contains("\nand \(count - 5) more\n") == (count > 5))
            #expect((problem.reason == problem.details) == (count <= 5))
            #expect(files.allSatisfy(problem.details.contains))
        }
    }

    @Test
    func `is the same as before when a project fails for the same reason again`() {
        func problem(_ output: String) -> Problem {
            .init(title: "Could not read PlantCare", error: GitFailure(command: "git status", output: output))
        }

        let first: Problem = problem("fatal: bad object HEAD")
        let again: Problem = problem("fatal: bad object HEAD")
        #expect(first == again)
        #expect(first != problem("fatal: not a git repository"))
    }
}
