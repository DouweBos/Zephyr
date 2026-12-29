// Telemetry/PostHogTelemetrySink.swift
// Zephyr
//
// The only file that imports PostHog: ZephyrKit's consent gate hands it events already allowed out.

import Foundation
import PostHog
import ZephyrKit

final class PostHogTelemetrySink: TelemetrySink {
    /// `installID` is a random UUID kept on this device; it's never linked to an account and `identify` is never called.
    init(key: String, host: String, installID: UUID) {
        let config = PostHogConfig(projectToken: key, host: host)
        // Nothing is captured that Zephyr didn't ask for.
        config.captureApplicationLifecycleEvents = false
        config.captureScreenViews = false
        config.enableSwizzling = false
        config.preloadFeatureFlags = false
        config.personProfiles = .identifiedOnly
        #if os(iOS)
        config.captureElementInteractions = false
        config.sessionReplay = false
        #endif
        // Low volume: each event goes as it happens rather than a batch lost when the app is closed mid-flush.
        config.flushAt = 1
        config.getAnonymousId = { _ in installID }
        PostHogSDK.shared.setup(config)
    }

    func send(_ event: String, properties: [String: TelemetryValue]) {
        PostHogSDK.shared.capture(event, properties: properties.mapValues(\.plain))
    }

    func flush() {
        PostHogSDK.shared.flush()
    }
}

private extension TelemetryValue {
    var plain: Any {
        switch self {
        case .string(let value): value
        case .int(let value): value
        case .bool(let value): value
        }
    }
}
