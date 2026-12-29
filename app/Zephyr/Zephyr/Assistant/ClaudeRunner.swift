// Assistant/ClaudeRunner.swift
// Zephyr
//
// One print-mode turn of the bundled CLI as one of Zephyr's Claude accounts, streamed as typed events.

#if os(macOS)
import Foundation
import ZephyrKit

struct ClaudeRunner: ClaudeTurnStreaming {
    let configuration: ClaudeRunConfiguration

    /// Cancelling the consuming task (or dropping the stream) terminates the CLI.
    func stream(prompt: String, resume sessionID: String?) -> AsyncThrowingStream<ClaudeStreamEvent, Error> {
        let configuration = configuration
        return AsyncThrowingStream { continuation in
            let child = ClaudeChildProcess(url: configuration.cliURL, arguments: configuration.arguments(resume: sessionID),
                                           environment: configuration.environment, directory: configuration.workingDirectory)
            let task = Task.detached {
                do {
                    try FileManager.default.createDirectory(at: configuration.workingDirectory, withIntermediateDirectories: true)
                    try child.start()
                } catch {
                    continuation.finish(throwing: error)
                    return
                }
                child.write(prompt)
                child.closeInput()
                async let stderr = ClaudeProcess.collect(child.stderr)
                var buffer = LineBuffer()
                var completed = false
                for await chunk in child.stdout {
                    for line in buffer.append(chunk) {
                        for event in ClaudeStreamParser.events(fromLine: line) {
                            if case .completed = event { completed = true }
                            continuation.yield(event)
                        }
                    }
                }
                if let tail = buffer.flush() {
                    for event in ClaudeStreamParser.events(fromLine: tail) {
                        if case .completed = event { completed = true }
                        continuation.yield(event)
                    }
                }
                let errorText = await stderr
                let status = await child.waitForExit()
                if !completed && !Task.isCancelled {
                    // No result line: the CLI died before answering, so its stderr is the message.
                    let message = errorText.isEmpty ? "Claude exited with status \(status)." : errorText
                    continuation.yield(.completed(ClaudeRunSummary(isError: true, result: message,
                                                                   outcome: ClaudeAuthOutcome.classify(failureText: message))))
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in
                child.terminate()
                task.cancel()
            }
        }
    }

    func structured(prompt: String, schema: JSONValue) async throws -> JSONValue {
        try FileManager.default.createDirectory(at: configuration.workingDirectory, withIntermediateDirectories: true)
        let output = try await ClaudeProcess.run(configuration.cliURL,
                                                 arguments: configuration.arguments(outputFormat: "json", jsonSchema: schema.encoded()),
                                                 environment: configuration.environment, directory: configuration.workingDirectory,
                                                 stdin: prompt, timeout: .seconds(120))
        guard let json = try? JSONValue.parse(output.stdout) else {
            let message = output.stderr.isEmpty ? output.stdout : output.stderr
            throw ClaudeRunError(message: message.isEmpty ? "Claude returned nothing." : message,
                                 outcome: ClaudeAuthOutcome.classify(failureText: message))
        }
        let summary = ClaudeStreamParser.summary(from: json, line: output.stdout)
        if summary.isError { throw ClaudeRunError(message: summary.result ?? "Claude couldn't answer.", outcome: summary.outcome) }
        if let structured = json["structured_output"], structured != .null { return structured }
        guard let text = summary.result, let embedded = try? JSONValue.parse(text) else {
            throw ClaudeRunError(message: "Claude's answer wasn't in the expected format.", outcome: .unknown)
        }
        return embedded
    }
}
#endif
