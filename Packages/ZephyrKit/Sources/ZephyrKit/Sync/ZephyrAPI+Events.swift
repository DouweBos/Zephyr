import Foundation

/// A day of Zephyr Ride's calendar as its server answers it: the events everyone sees (`GET /api/world/events`), and for
/// a signed-in rider how each fits their plan, the offers, their race category and their sign-ups (`GET /api/events`).
public struct EventsAnswer: Codable, Hashable, Sendable {
  /// What an event is expected to cost the rider.
  public struct Load: Codable, Hashable, Sendable {
    public var minutes: Int
    public var intensityFactor: Double
    public var tss: Double
    public var needsRecovery: Bool
    public var isHighIntensity: Bool
  }

  public struct Fit: Codable, Hashable, Sendable {
    public struct Verdict: Codable, Hashable, Sendable {
      /// `ridesSession`, `standsIn` or `offPlan`.
      public var kind: String
      public var sessionID: String?
    }

    public struct Warning: Codable, Hashable, Sendable {
      public enum Kind: String, Codable, Sendable { case hardOnEasyDay, restDay, loadOff, tomorrowEases }
      public var kind: Kind
      public var message: String
    }

    public var eventID: String
    public var load: Load?
    public var verdict: Verdict
    public var warnings: [Warning]
  }

  /// `YYYY-MM-DD`, local to the rider.
  public var day: String
  public var events: [RideEvent]
  public var fits: [Fit]?
  /// Event ids, best first.
  public var offers: [String]?
  public var category: RaceCategory?
  public var signedUp: [String]?

  public init(day: String, events: [RideEvent], fits: [Fit]? = nil, offers: [String]? = nil, category: RaceCategory? = nil,
              signedUp: [String]? = nil) {
    self.day = day
    self.events = events
    self.fits = fits
    self.offers = offers
    self.category = category
    self.signedUp = signedUp
  }
}

/// The event the ride engine runs once the rider has signed up, and the day its field is drawn from.
public struct EventSignupAnswer: Codable, Hashable, Sendable {
  public var event: RideEvent
  public var fieldSeed: Int
}

extension ZephyrAPI {
  /// The rider's calendar for `day` in `timeZone`.
  public func events(day: String, timeZone: TimeZone = Calendar.training.timeZone) async throws -> EventsAnswer {
    try await get("api/events?day=\(day)&tz=\(Self.zone(timeZone))")
  }

  /// The calendar everyone sees, signed in or not.
  public func worldEvents(day: String, timeZone: TimeZone = Calendar.training.timeZone) async throws -> EventsAnswer {
    try await get("api/world/events?day=\(day)&tz=\(Self.zone(timeZone))", authenticated: false)
  }

  public func signUp(eventID: String, timeZone: TimeZone = Calendar.training.timeZone) async throws -> EventSignupAnswer {
    try await send("POST", "api/events/\(eventID)/signup?tz=\(Self.zone(timeZone))", body: Optional<String>.none)
  }

  private static func zone(_ timeZone: TimeZone) -> String {
    timeZone.identifier.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "UTC"
  }
}
