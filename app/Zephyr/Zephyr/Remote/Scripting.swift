// Remote/Scripting.swift
// Zephyr
//
// AppleScript and command-line helpers for the remote's Mac pages, run off the main thread.

#if os(macOS)
import Foundation

enum Scripting {
    /// Runs AppleScript and returns its trimmed output; empty on failure (e.g. Automation not allowed).
    static func osascript(_ script: String) async -> String {
        await run("/usr/bin/osascript", ["-e", script])
    }

    static func run(_ path: String, _ arguments: [String]) async -> String {
        await Task.detached {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: path)
            process.arguments = arguments
            let output = Pipe()
            process.standardOutput = output
            process.standardError = FileHandle.nullDevice
            do {
                try process.run()
                process.waitUntilExit()
            } catch {
                return ""
            }
            let data = output.fileHandleForReading.readDataToEndOfFile()
            return (String(bytes: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }.value
    }

    /// The first executable named `tool` in the usual install locations.
    static func find(_ tool: String) -> String? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return ["/opt/homebrew/bin", "/usr/local/bin", "\(home)/.local/bin", "\(home)/Library/Python/3.12/bin"]
            .map { "\($0)/\(tool)" }
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }
}
#endif
