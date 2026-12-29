// Telemetry/CrashDiagnostics.swift
// Zephyr
//
// Crash and hang reports through MetricKit, which delivers them on the next launch (so they name the build that crashed).

import Foundation
import MetricKit
import ZephyrKit

final class CrashDiagnostics: NSObject, MXMetricManagerSubscriber {
    weak var telemetry: TelemetryClient?

    func subscribe() {
        MXMetricManager.shared.add(self)
    }

    nonisolated func didReceive(_ payloads: [MXDiagnosticPayload]) {
        // The payload types aren't Sendable, so only the strings cross to the main actor.
        let reports = payloads.flatMap(Self.reports(in:))
        guard !reports.isEmpty else { return }
        Task { @MainActor [weak self] in
            for report in reports {
                self?.telemetry?.captureError(type: report.type, message: report.message, source: "metrickit", extra: [
                    "$exception_stack_trace_raw": .string(report.stackTrace), "$exception_level": .string(report.level),
                    "crashed_app_version": .string(report.appVersion)
                ])
            }
            self?.telemetry?.flush()
        }
    }

    private struct Report: Sendable {
        var type: String
        var message: String
        var stackTrace: String
        var level: String
        var appVersion: String
    }

    nonisolated private static func reports(in payload: MXDiagnosticPayload) -> [Report] {
        let crashes = (payload.crashDiagnostics ?? []).map { crash in
            Report(type: describe(crash), message: crash.terminationReason ?? "Crash", stackTrace: stackTrace(crash.callStackTree),
                   level: "error", appVersion: crash.metaData.applicationBuildVersion)
        }
        let hangs = (payload.hangDiagnostics ?? []).map { hang in
            Report(type: "Hang", message: "The app was unresponsive for \(hang.hangDuration).",
                   stackTrace: stackTrace(hang.callStackTree), level: "warning", appVersion: hang.metaData.applicationBuildVersion)
        }
        return crashes + hangs
    }

    /// The mach exception and signal together identify a crash; neither is reliably there alone.
    nonisolated private static func describe(_ crash: MXCrashDiagnostic) -> String {
        let parts = [crash.exceptionType.map { "exception \($0)" }, crash.signal.map { "signal \($0)" }].compactMap(\.self)
        return parts.isEmpty ? "Crash" : parts.joined(separator: " / ")
    }

    nonisolated private static func stackTrace(_ tree: MXCallStackTree) -> String {
        String(TelemetryClient.scrub(String(bytes: tree.jsonRepresentation(), encoding: .utf8) ?? "").prefix(20000))
    }
}
