//
//  LoginShell.swift
//
//  Copyright © 2026 Rivia Corp s.r.o.
//

import Foundation

nonisolated enum LoginShell {
    struct Unreadable: Error {
        let shell: String
        let output: String
    }

    /// Reads the environment a terminal would have.
    ///
    /// Apps opened from the Dock get a minimal `PATH`, so Git hooks would not find Homebrew's SwiftFormat, SwiftLint
    /// and Lefthook, and every push from here would fail.
    static func environment() async throws -> [String: String] {
        guard let shellPath: UnsafeMutablePointer<CChar> = getpwuid(getuid())?.pointee.pw_shell else {
            throw Unreadable(shell: "unknown", output: "This user account has no login shell.")
        }

        let shell: String = .init(cString: shellPath)
        let inherited: [String: String] = ProcessInfo.processInfo.environment.filter { name, _ in
            ["HOME", "LOGNAME", "SSH_AUTH_SOCK", "TMPDIR", "USER"].contains(name)
        }
        let output: ProcessRunner.Output = try await ProcessRunner.run(
            // The leading separator keeps anything the shell's startup files print out of the first variable.
            [shell, "-l", "-c", #"/usr/bin/printf '\0'; /usr/bin/env -0"#],
            in: .homeDirectory,
            environment: inherited.merging(["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]) { $1 },
            timeLimit: .seconds(20),
        )
        let variables: [String: String] = self.parse(output.standardOutput)
        guard output.status == 0, variables["PATH"] != nil else {
            throw Unreadable(shell: shell, output: String(gitOutput: output.standardError))
        }

        return variables
    }

    static func parse(_ data: Data) -> [String: String] {
        let entries: [(String, String)] = data.split(separator: 0)
            .dropFirst(data.first == 0 ? 0 : 1)
            .compactMap { entry in
                guard let separator: Data.Index = entry.firstIndex(of: UInt8(ascii: "=")) else {
                    return nil
                }

                return (
                    String(gitOutput: entry[..<separator]),
                    String(gitOutput: entry[entry.index(after: separator)...]),
                )
            }
        return Dictionary(entries) { $1 }
    }
}
