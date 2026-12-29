import Foundation
import Observation

/// How much this install shares. `presence`, the default, sends one heartbeat per launch; `full` is opted into.
public enum TelemetryMode: String, Sendable {
  case presence
  case full
}

/// Where events leave the device: PostHog in the app. No sink (the mock, tests, no key, Debug) sends nothing.
public protocol TelemetrySink: AnyObject {
  func send(_ event: String, properties: [String: TelemetryValue])
  func flush()
}

/// What the app reports through. Calls come from `AppSession.handle(_:)` and ViewModel functions, never from views.
public protocol Telemetry: AnyObject {
  var mode: TelemetryMode { get }
  /// Set once the rider has made the choice, so onboarding asks only once per install.
  var hasAnsweredConsent: Bool { get }
  func setMode(_ mode: TelemetryMode)
  func capture(_ event: TelemetryEvent)
  /// A screen by its route name (a tab, `session`, `onboarding`), never a title or an id.
  func screen(_ name: String)
  /// `extra` is for crash reports: an already scrubbed stack trace and the build that crashed.
  func captureError(type: String, message: String, source: String, extra: [String: TelemetryValue])
  func flush()
}

public extension Telemetry {
  func captureError(type: String, message: String, source: String) {
    captureError(type: type, message: message, source: source, extra: [:])
  }
}

/// The consent gate in front of a sink, the same rules as Argus's: a random install id, no identify, no autocapture;
/// `presence` sends only the launch heartbeat, `full` the catalog, screens and errors.
@Observable
public final class TelemetryClient: Telemetry {
  public enum Key {
    public static let mode = "ZephyrTelemetryMode"
    public static let consentSeen = "ZephyrTelemetryConsentSeen"
  }

  public private(set) var mode: TelemetryMode
  public private(set) var hasAnsweredConsent: Bool
  @ObservationIgnored private let sink: (any TelemetrySink)?
  @ObservationIgnored private let defaults: UserDefaults?
  @ObservationIgnored private var baseProperties: [String: TelemetryValue]
  @ObservationIgnored private let heartbeatURL: String
  @ObservationIgnored private var started = false

  /// `defaults` nil keeps the choice in memory, as the mock does.
  public init(sink: (any TelemetrySink)?, defaults: UserDefaults?, baseProperties: [String: TelemetryValue] = [:],
              heartbeatURL: String = "zephyr:///") {
    self.sink = sink
    self.defaults = defaults
    self.baseProperties = baseProperties
    self.heartbeatURL = heartbeatURL
    mode = defaults?.string(forKey: Key.mode).flatMap(TelemetryMode.init(rawValue:)) ?? .presence
    hasAnsweredConsent = defaults?.bool(forKey: Key.consentSeen) ?? false
  }

  /// Sends nothing, ever: the mock, previews and tests.
  public static func off() -> TelemetryClient { TelemetryClient(sink: nil, defaults: nil) }

  public var isSending: Bool { sink != nil }

  /// Only a release build with a key sends; the mock never does, and Debug only when asked to (`-ZephyrTelemetry YES`).
  public static func sends(key: String?, isMock: Bool, isDebug: Bool, debugOptIn: Bool) -> Bool {
    guard let key, !key.isEmpty, !isMock else { return false }
    return !isDebug || debugOptIn
  }

  /// Once per launch: the heartbeat, then `app_launched` when sharing.
  public func start() {
    guard !started else { return }
    started = true
    sink?.send("$pageview", properties: [
      "$current_url": .string(heartbeatURL), "$pathname": .string("/"),
      "app_version": baseProperties["app_version"] ?? .string(""), "source": .string("heartbeat"),
      "product": baseProperties["product"] ?? .string("zephyr"),
    ])
    capture(.launched)
  }

  /// Late-known device facts (a TestFlight install, say) join every later event.
  public func addBaseProperties(_ properties: [String: TelemetryValue]) {
    baseProperties.merge(properties) { _, new in new }
  }

  public func setMode(_ next: TelemetryMode) {
    defaults?.set(true, forKey: Key.consentSeen)
    defaults?.set(next.rawValue, forKey: Key.mode)
    hasAnsweredConsent = true
    guard next != mode else { return }
    if next == .full {
      mode = .full
      capture(.telemetryEnabled)
      return
    }
    // Recorded before the gate closes on it.
    capture(.telemetryDisabled)
    mode = .presence
    sink?.flush()
  }

  public func capture(_ event: TelemetryEvent) {
    send(event.name, event.properties)
  }

  public func screen(_ name: String) {
    send("$screen", ["$screen_name": .string(name)])
  }

  public func captureError(type: String, message: String, source: String, extra: [String: TelemetryValue]) {
    send("$exception", [
      "$exception_type": .string(type), "$exception_message": .string(String(Self.scrub(message).prefix(2000))),
      "$exception_level": .string("error"), "source": .string(source),
    ].merging(extra) { _, new in new })
  }

  public func flush() { sink?.flush() }

  private func send(_ name: String, _ properties: [String: TelemetryValue]) {
    guard let sink, mode == .full else { return }
    sink.send(name, properties: baseProperties.merging(properties) { _, new in new })
  }

  /// Paths and email addresses out of a message, which otherwise ride along inside errors.
  public nonisolated static func scrub(_ message: String) -> String {
    var scrubbed = message
    for (pattern, replacement) in [
      ("/Users/[^/\\s'\")]+", "/Users/<user>"),
      ("/var/mobile/Containers/[^\\s'\")]+", "/var/mobile/Containers/<path>"),
      ("/private/var/[^\\s'\")]+", "/private/var/<path>"),
      ("[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\\.[A-Za-z]{2,}", "<email>"),
    ] {
      scrubbed = scrubbed.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
    }
    return scrubbed
  }
}
