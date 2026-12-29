import Foundation

/// One property value: booleans, counts, enums and buckets only, never free text a rider wrote.
public enum TelemetryValue: Sendable, Equatable {
  case string(String)
  case int(Int)
  case bool(Bool)
}

/// Every event the apps send, with its properties on the case, so the wrong properties don't compile.
/// Nothing here carries a name, an id, a number about the rider's body or riding, a place or plan contents.
public enum TelemetryEvent: Sendable, Equatable {
  /// How a ride is ridden: the plain indoor ride, or Zephyr Ride's route, free ride, workout or event.
  public enum RideKind: String, Sendable {
    case indoor, route, workout, event
    case freeRide = "free_ride"
  }

  case launched
  case telemetryEnabled
  case telemetryDisabled
  /// A menu, shortcut, button or `-ZephyrAction` routed through the app's one action handler.
  case actionPerformed(action: String)
  case rideStarted(kind: RideKind, planned: Bool)
  /// `minutes` only ever leaves as a coarse bucket.
  case rideEnded(kind: RideKind, saved: Bool, minutes: Int)
  case strengthLogged(planned: Bool)
  case onboardingCompleted(fromSample: Bool)
  case signedIn
  case sessionShuffled(found: Bool)
  case activityRated
  case ftpAccepted

  public var name: String {
    switch self {
    case .launched: "app_launched"
    case .telemetryEnabled: "telemetry_enabled"
    case .telemetryDisabled: "telemetry_disabled"
    case .actionPerformed: "action_performed"
    case .rideStarted: "ride_started"
    case .rideEnded: "ride_ended"
    case .strengthLogged: "strength_logged"
    case .onboardingCompleted: "onboarding_completed"
    case .signedIn: "signed_in"
    case .sessionShuffled: "session_shuffled"
    case .activityRated: "activity_rated"
    case .ftpAccepted: "ftp_accepted"
    }
  }

  public var properties: [String: TelemetryValue] {
    switch self {
    case .launched, .telemetryEnabled, .telemetryDisabled, .signedIn, .activityRated, .ftpAccepted: [:]
    case .actionPerformed(let action): ["action": .string(action)]
    case .rideStarted(let kind, let planned): ["kind": .string(kind.rawValue), "planned": .bool(planned)]
    case .rideEnded(let kind, let saved, let minutes):
      ["kind": .string(kind.rawValue), "saved": .bool(saved), "duration_bucket": .string(Self.durationBucket(minutes))]
    case .strengthLogged(let planned): ["planned": .bool(planned)]
    case .onboardingCompleted(let fromSample): ["from_sample": .bool(fromSample)]
    case .sessionShuffled(let found): ["found": .bool(found)]
    }
  }

  /// Wide enough that a ride's length says how the app is used, not how the rider trains.
  static func durationBucket(_ minutes: Int) -> String {
    switch minutes {
    case ..<15: "<15m"
    case ..<30: "15-30m"
    case ..<60: "30-60m"
    case ..<90: "60-90m"
    default: "90m+"
    }
  }
}
