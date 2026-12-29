// Telemetry/AppTelemetry.swift
// Zephyr
//
// The Mac's or iPhone's one telemetry client, shared by every rider: PostHog when a key is built in, nothing otherwise.

import Foundation
import StoreKit
import ZephyrKit

enum AppTelemetry {
    static let installIDKey = "ZephyrTelemetryID"
    private static let crashes = CrashDiagnostics()

    /// A Release build with `ZEPHYR_POSTHOG_KEY` set sends; Debug only with `-ZephyrTelemetry YES`; the mock never.
    static func live(defaults: UserDefaults = .standard) -> TelemetryClient {
        let key = AppConfig.postHogKey
        let sends = TelemetryClient.sends(key: key, isMock: LaunchOptions.isMock || LaunchOptions.isSandboxed,
                                          isDebug: isDebug, debugOptIn: LaunchOptions.telemetry)
        let sink = sends ? key.map { PostHogTelemetrySink(key: $0, host: AppConfig.postHogHost, installID: installID(defaults)) } : nil
        let client = TelemetryClient(sink: sink, defaults: defaults, baseProperties: baseProperties,
                                     heartbeatURL: "zephyr-\(platform):///")
        guard sink != nil else { return client }
        installExceptionHandler(client)
        crashes.telemetry = client
        crashes.subscribe()
        #if os(iOS)
        Task { client.addBaseProperties(["is_testflight": .bool(await sandboxed())]) }
        #endif
        return client
    }

    private static var isDebug: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }

    static var platform: String {
        #if os(macOS)
        "macos"
        #else
        "ios"
        #endif
    }

    /// Only in `full` mode: the heartbeat carries the product and version alone.
    private static var baseProperties: [String: TelemetryValue] {
        let os = ProcessInfo.processInfo.operatingSystemVersion
        return [
            "product": .string("zephyr"),
            "app_version": .string(Bundle.main.shortVersion),
            "build_number": .string(Bundle.main.buildNumber),
            "platform": .string(platform),
            "client": .string(platform),
            "os_version": .string("\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)"),
            "device_model": .string(deviceModel)
        ]
    }

    /// The hardware identifier (`Mac15,3`, `iPhone16,1`), never the name the rider gave the device.
    private static var deviceModel: String {
        #if os(macOS)
        var size = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var model = [CChar](repeating: 0, count: max(size, 1))
        sysctlbyname("hw.model", &model, &size, nil, 0)
        return String(bytes: model.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }, encoding: .utf8) ?? ""
        #else
        var system = utsname()
        uname(&system)
        return withUnsafeBytes(of: &system.machine) { raw in
            String(bytes: raw.prefix { $0 != 0 }, encoding: .utf8) ?? ""
        }
        #endif
    }

    private static func installID(_ defaults: UserDefaults) -> UUID {
        if let stored = defaults.string(forKey: installIDKey).flatMap(UUID.init(uuidString:)) { return stored }
        let fresh = UUID()
        defaults.set(fresh.uuidString, forKey: installIDKey)
        return fresh
    }

    #if os(iOS)
    /// TestFlight installs are signed for the sandbox store.
    private static func sandboxed() async -> Bool {
        switch try? await AppTransaction.shared {
        case .verified(let transaction), .unverified(let transaction, _): transaction.environment == .sandbox
        case nil: false
        }
    }
    #endif

    /// Objective-C exceptions only; Swift traps and signals arrive through MetricKit on the next launch.
    private static func installExceptionHandler(_ client: TelemetryClient) {
        exceptionClient = client
        NSSetUncaughtExceptionHandler { exception in
            MainActor.assumeIsolated {
                AppTelemetry.exceptionClient?.captureError(type: exception.name.rawValue, message: exception.reason ?? "",
                                                           source: "uncaughtException")
                AppTelemetry.exceptionClient?.flush()
            }
        }
    }

    private static var exceptionClient: TelemetryClient?
}
