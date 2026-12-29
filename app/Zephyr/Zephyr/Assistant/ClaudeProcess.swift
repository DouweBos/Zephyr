// Assistant/ClaudeProcess.swift
// Zephyr
//
// A `claude` child process with piped stdio, read as async chunk streams so long runs never block a thread.

#if os(macOS)
import Foundation

struct ClaudeProcessOutput: Sendable, Hashable {
    var stdout: String
    var stderr: String
    var status: Int32
}

nonisolated final class ClaudeChildProcess: @unchecked Sendable {
    let stdout: AsyncStream<Data>
    let stderr: AsyncStream<Data>

    private let process = Process()
    private let input = Pipe()
    private let lock = NSLock()
    private var exitStatus: Int32?
    private var exitWaiters: [CheckedContinuation<Int32, Never>] = []

    // Writing to a child that already exited raises SIGPIPE, which would kill Zephyr instead of failing the write.
    private static let ignoreSIGPIPE: Void = { signal(SIGPIPE, SIG_IGN) }()

    init(url: URL, arguments: [String], environment: [String: String], directory: URL? = nil) {
        Self.ignoreSIGPIPE
        process.executableURL = url
        process.arguments = arguments
        process.environment = environment
        if let directory { process.currentDirectoryURL = directory }
        process.standardInput = input
        stdout = Self.stream(from: process, keyPath: \.standardOutput)
        stderr = Self.stream(from: process, keyPath: \.standardError)
        process.terminationHandler = { [weak self] process in self?.finish(process.terminationStatus) }
    }

    private static func stream(from process: Process, keyPath: ReferenceWritableKeyPath<Process, Any?>) -> AsyncStream<Data> {
        let pipe = Pipe()
        process[keyPath: keyPath] = pipe
        return AsyncStream { continuation in
            pipe.fileHandleForReading.readabilityHandler = { handle in
                let data = handle.availableData
                if data.isEmpty {
                    handle.readabilityHandler = nil
                    continuation.finish()
                } else {
                    continuation.yield(data)
                }
            }
        }
    }

    func start() throws { try process.run() }

    func write(_ text: String) { try? input.fileHandleForWriting.write(contentsOf: Data(text.utf8)) }

    func closeInput() { try? input.fileHandleForWriting.close() }

    func terminate() {
        if process.isRunning { process.terminate() }
    }

    func waitForExit() async -> Int32 {
        await withCheckedContinuation { continuation in
            lock.lock()
            if let exitStatus {
                lock.unlock()
                continuation.resume(returning: exitStatus)
            } else {
                exitWaiters.append(continuation)
                lock.unlock()
            }
        }
    }

    private func finish(_ status: Int32) {
        lock.lock()
        exitStatus = status
        let waiters = exitWaiters
        exitWaiters = []
        lock.unlock()
        waiters.forEach { $0.resume(returning: status) }
    }
}

nonisolated enum ClaudeProcess {
    /// Runs to completion, feeding `stdin` if given. Cancelling the task or passing `timeout` terminates the child.
    static func run(_ url: URL, arguments: [String], environment: [String: String], directory: URL? = nil,
                    stdin: String? = nil, timeout: Duration? = nil) async throws -> ClaudeProcessOutput {
        let child = ClaudeChildProcess(url: url, arguments: arguments, environment: environment, directory: directory)
        try child.start()
        if let stdin { child.write(stdin) }
        child.closeInput()
        let watchdog = timeout.map { limit in
            Task.detached {
                try? await Task.sleep(for: limit)
                if !Task.isCancelled { child.terminate() }
            }
        }
        defer { watchdog?.cancel() }
        return try await withTaskCancellationHandler {
            async let out = collect(child.stdout)
            async let err = collect(child.stderr)
            let (stdout, stderr) = await (out, err)
            let status = await child.waitForExit()
            try Task.checkCancellation()
            return ClaudeProcessOutput(stdout: stdout.trimmingCharacters(in: .whitespacesAndNewlines),
                                       stderr: stderr.trimmingCharacters(in: .whitespacesAndNewlines), status: status)
        } onCancel: {
            child.terminate()
        }
    }

    static func collect(_ stream: AsyncStream<Data>) async -> String {
        var data = Data()
        for await chunk in stream { data.append(chunk) }
        return String(bytes: data, encoding: .utf8) ?? ""
    }
}

/// Splits a byte stream into lines, keeping a partial last line until its newline arrives.
nonisolated struct LineBuffer {
    private var pending = Data()

    mutating func append(_ data: Data) -> [String] {
        pending.append(data)
        var lines: [String] = []
        while let newline = pending.firstIndex(of: 0x0A) {
            lines.append(String(bytes: pending[pending.startIndex..<newline], encoding: .utf8) ?? "")
            pending.removeSubrange(pending.startIndex...newline)
        }
        return lines
    }

    /// The unterminated tail, e.g. a prompt waiting for input.
    var partial: String { String(bytes: pending, encoding: .utf8) ?? "" }

    mutating func flush() -> String? {
        defer { pending.removeAll() }
        return pending.isEmpty ? nil : String(bytes: pending, encoding: .utf8) ?? ""
    }
}
#endif
