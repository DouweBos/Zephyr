import Foundation

/// What each workout destination took from a send.
public struct PlanSendAnswer: Codable, Hashable, Sendable {
  public struct Delivery: Codable, Hashable, Sendable {
    public var provider: String
    public var sent: Int
    public var failed: Bool
    public var results: [WorkoutDeliveryResult]
  }
  public var deliveries: [Delivery]
}

public struct PlanCalendarAnswer: Codable, Hashable, Sendable {
  public var sent: Int
  public var removed: Int
}

/// One Plan in your calendar event as the backend decides it (`GET /api/plan/calendar`): the app only writes it.
public struct CalendarEventAnswer: Codable, Hashable, Sendable {
  public var sessionId: String
  public var title: String
  /// `YYYY-MM-DD` in the training calendar.
  public var day: String
  public var notes: String
  public var minutes: Int
  /// A timed block's start, ISO 8601; nil is all day.
  public var start: String?

  public init(sessionId: String, title: String, day: String, notes: String, minutes: Int, start: String? = nil) {
    self.sessionId = sessionId
    self.title = title
    self.day = day
    self.notes = notes
    self.minutes = minutes
    self.start = start
  }
}

/// The account's sending settings, the same on every client (`GET /api/delivery`).
public struct DeliveryState: Codable, Hashable, Sendable {
  public struct Destination: Codable, Hashable, Sendable {
    public var provider: String
    public var calendar: Bool
    /// Milliseconds since 1970, as the backend keeps them.
    public var lastSentAt: Double?
    public var lastCalendarAt: Double?
  }
  /// A replan, from any client, sends each connected destination the coming rides it changed.
  public var autoSend: Bool
  /// Providers already offered the last 90 days of rides, once per account.
  public var pastRidesOffered: [String]
  public var destinations: [Destination]

  public init(autoSend: Bool = true, pastRidesOffered: [String] = [], destinations: [Destination] = []) {
    self.autoSend = autoSend
    self.pastRidesOffered = pastRidesOffered
    self.destinations = destinations
  }

  public func destination(_ provider: ProviderID) -> Destination? { destinations.first { $0.provider == provider.rawValue } }
}

/// A ride file read into the history, the replan, and how each connected provider took it.
public struct RideImportAnswer: Decodable, Sendable {
  public var replan: ReplanAnswer
  public var format: String
  /// Each connected provider that takes rides: "sent", "rejected" or "failed".
  public var uploads: [String: String]

  private enum CodingKeys: String, CodingKey { case format, uploads }

  public init(from decoder: any Decoder) throws {
    replan = try ReplanAnswer(from: decoder)
    let c = try decoder.container(keyedBy: CodingKeys.self)
    format = try c.decode(String.self, forKey: .format)
    uploads = try c.decodeIfPresent([String: String].self, forKey: .uploads) ?? [:]
  }
}

extension ZephyrAPI {
  /// The backend builds the rides at the rider's FTP and sends them: the next seven days', the sessions named, or one
  /// workout on its own for today; to every connected destination, or the one named.
  public func sendPlan(to provider: ProviderID? = nil, sessionIDs: [String]? = nil, workoutID: String? = nil) async throws -> PlanSendAnswer {
    struct Body: Encodable { var provider: String?; var sessionIds: [String]?; var workoutId: String? }
    return try await send("POST", "api/plan/send", body: Body(provider: provider?.rawValue, sessionIds: sessionIDs, workoutId: workoutID))
  }

  /// The account's calendar toggle: on puts the coming week on the calendar and keeps it there; off takes it off.
  public func setCalendar(_ provider: ProviderID, on: Bool) async throws -> PlanCalendarAnswer {
    struct Body: Encodable { var on: Bool }
    return try await send("PUT", "api/plan/calendar/\(provider.rawValue)", body: Body(on: on))
  }

  /// Plan in your calendar's events from today on, titles, notes and times decided by the backend.
  public func planCalendarEvents() async throws -> [CalendarEventAnswer] {
    struct Response: Decodable { var events: [CalendarEventAnswer] }
    let response: Response = try await get("api/plan/calendar")
    return response.events
  }

  public func delivery() async throws -> DeliveryState { try await get("api/delivery") }

  public func updateDelivery(autoSend: Bool? = nil, pastRidesOffered: [String]? = nil) async throws -> DeliveryState {
    struct Body: Encodable { var autoSend: Bool?; var pastRidesOffered: [String]? }
    return try await send("PATCH", "api/delivery", body: Body(autoSend: autoSend, pastRidesOffered: pastRidesOffered))
  }

  /// The coming week's indoor rides as Zwift files, or one planned ride's.
  public func planZwo(sessionID: String? = nil) async throws -> [ZwoFile] {
    struct Response: Decodable { var files: [ZwoFile] }
    let query = sessionID.flatMap { $0.addingPercentEncoding(withAllowedCharacters: .alphanumerics) }.map { "?sessionId=\($0)" } ?? ""
    let response: Response = try await get("api/plan/zwo\(query)")
    return response.files
  }

  /// One workout, the library's or the rider's own, as a Zwift file at the rider's FTP.
  public func workoutZwo(id: String) async throws -> ZwoFile {
    try await get("api/workouts/\(id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id)/zwo")
  }

  /// A workout file read into a draft by the backend, not yet saved.
  public func importWorkout(_ data: Data, fileName: String) async throws -> WorkoutImport {
    var draft: WorkoutImport = try await upload("api/workouts/import", data: data, fileName: fileName)
    draft.fileName = fileName
    return draft
  }

  /// A ride file (.fit, .gpx, .tcx) read into the history, replanned from and sent on to the providers that take rides.
  public func importRide(_ data: Data, fileName: String) async throws -> RideImportAnswer {
    try await upload("api/activities/import", data: data, fileName: fileName)
  }
}
