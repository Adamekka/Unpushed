//
//  TestRepository.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation

/// A clone in a temporary directory with its own local "GitHub".
final class TestRepository {
    /// Personal settings, such as commit signing, must not change what the tests see.
    static let environment: [String: String] = [
        "GIT_AUTHOR_EMAIL": "test@example.com",
        "GIT_AUTHOR_NAME": "Test",
        "GIT_COMMITTER_EMAIL": "test@example.com",
        "GIT_COMMITTER_NAME": "Test",
        "GIT_CONFIG_GLOBAL": "/dev/null",
        "PATH": "/opt/homebrew/bin:/usr/bin:/bin",
    ]

    let parent: TestDirectory
    /// The path looks like the organization's address, so the app recognizes the clone.
    let gitHub: URL
    let repository: GitRepository

    var directory: URL {
        self.repository.directory
    }

    var git: Git {
        self.repository.git
    }

    convenience init(name: String) async throws {
        try await self.init(name: name, in: TestDirectory())
    }

    init(name: String, in parent: TestDirectory) async throws {
        self.parent = parent
        self.gitHub = parent.url.appending(path: "github.com/RiviaCorp/\(name).git", directoryHint: .isDirectory)
        self.repository = GitRepository(
            directory: parent.url.appending(path: name, directoryHint: .isDirectory),
            name: name,
            git: Git(loginEnvironment: Self.environment),
        )

        let gitHubPath: String = self.gitHub.path(percentEncoded: false)
        try await self.git.run(["init", "--bare", "-b", "main", gitHubPath], in: parent.url, timeLimit: .seconds(30))
        try await self.git.run(["init", "-b", "main", name], in: parent.url, timeLimit: .seconds(30))
        try await self.run("remote", "add", "origin", gitHubPath)
    }

    @discardableResult
    func run(_ arguments: String...) async throws -> String {
        let output: Data = try await self.git.run(arguments, in: self.directory, timeLimit: .seconds(30))
        return String(gitOutput: output).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func write(_ text: String, to path: String) throws {
        try Data(text.utf8).write(to: self.directory.appending(path: path))
    }

    func commit(_ subject: String) async throws {
        try self.write(subject, to: "file.txt")
        try await self.run("add", "--all")
        try await self.run("commit", "--message", subject)
    }

    /// Adds a commit to main on "GitHub" only, as if it was pushed from another Mac.
    func commitOnGitHub(_ subject: String, changing path: String) async throws {
        try self.write(subject, to: path)
        try await self.run("add", "--all")
        try await self.run("commit", "--message", subject)
        try await self.run("push", "origin", "main")
        try await self.run("reset", "--hard", "HEAD~1")
    }

    /// Installs a script that Git runs, such as `pre-push` in the clone or `post-receive` on "GitHub".
    func writeHook(_ name: String, in gitDirectory: URL, _ script: String) throws {
        let hook: URL = gitDirectory.appending(path: "hooks/\(name)")
        try Data("#!/bin/sh\n\(script)\n".utf8).write(to: hook)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: hook.path(percentEncoded: false),
        )
    }

    /// The same clone, but `script` runs right before each Git command of the app whose arguments match `pattern`, as
    /// if
    /// someone else did it at that moment. The script finds the real Git first.
    func repository(running script: String, before pattern: String) throws -> GitRepository {
        let path: String = Self.environment["PATH"]!
        let tools: URL = self.parent.url.appending(path: "tools", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: tools, withIntermediateDirectories: true)
        let git: URL = tools.appending(path: "git")
        try Data(
            """
            #!/bin/sh
            PATH="\(path)"
            case "$*" in
                \(pattern)) (\(script)) > /dev/null 2>&1 ;;
            esac
            exec git "$@"

            """.utf8,
        ).write(to: git)
        try FileManager.default.setAttributes(
            [.posixPermissions: 0o755],
            ofItemAtPath: git.path(percentEncoded: false),
        )
        return GitRepository(
            directory: self.directory,
            name: self.repository.name,
            git: Git(loginEnvironment: Self.environment.merging([
                "PATH": "\(tools.path(percentEncoded: false)):\(path)",
            ]) { $1 }),
        )
    }

    /// Uses the real lefthook, because the app depends on what it prints and when it skips checks.
    func installLefthook(_ configuration: String) async throws {
        try self.write(configuration, to: "lefthook.yml")
        _ = try await ProcessRunner.run(
            ["lefthook", "install"],
            in: self.directory,
            environment: self.git.environment,
            timeLimit: .seconds(10),
        )
    }

    /// The subject of the newest commit of a branch on "GitHub".
    func subjectOnGitHub(of branch: String) async throws -> String {
        let output: Data = try await self.git.run(
            ["log", "--max-count=1", "--format=%s", branch],
            in: self.gitHub,
            timeLimit: .seconds(30),
        )
        return String(gitOutput: output).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Puts a first commit on both staging and prod.
    func addEnvironments() async throws {
        try await self.run("switch", "--create", "staging")
        try await self.commit("first")
        try await self.run("push", "--set-upstream", "origin", "staging", "staging:prod")
    }
}
