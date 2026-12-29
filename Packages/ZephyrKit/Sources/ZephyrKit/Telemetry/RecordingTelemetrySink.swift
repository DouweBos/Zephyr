import Foundation

/// Keeps what would have been sent, for tests; it never leaves the process.
public final class RecordingTelemetrySink: TelemetrySink {
  public struct Sent: Equatable, Sendable {
    public let event: String
    public let properties: [String: TelemetryValue]
  }

  public private(set) var sent: [Sent] = []
  public private(set) var flushes = 0

  public init() {}

  public var events: [String] { sent.map(\.event) }

  public func send(_ event: String, properties: [String: TelemetryValue]) {
    sent.append(Sent(event: event, properties: properties))
  }

  public func flush() { flushes += 1 }
}
