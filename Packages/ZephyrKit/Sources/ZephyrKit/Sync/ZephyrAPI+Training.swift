import Foundation

/// The rider's profile as the backend keeps it: the engine's whole AthleteProfile, check-ins and health included.
public struct ProfileAnswer: Codable, Hashable, Sendable {
  public var profile: AthleteProfile
  public var onboarded: Bool
}

/// The rider's plan at a revision; `plan` is nil before onboarding. `actions` is what the planner allows on each planned
/// session from today on, by session id.
public struct PlanAnswer: Codable, Hashable, Sendable {
  public var revision: Int
  public var plan: TrainingPlan?
  public var actions: [String: SessionActions]?

  public init(revision: Int, plan: TrainingPlan?, actions: [String: SessionActions]? = nil) {
    self.revision = revision
    self.plan = plan
    self.actions = actions
  }
}

/// Whether the planner would take an action, and why not when it wouldn't.
public struct Allowed: Codable, Hashable, Sendable {
  public var allowed: Bool
  public var reason: String?

  public init(allowed: Bool, reason: String? = nil) {
    self.allowed = allowed
    self.reason = reason
  }
}

/// What the planner allows on one planned session, as the backend answers it with the plan; the apps only show it.
public struct SessionActions: Codable, Hashable, Sendable {
  public struct MoveTarget: Codable, Hashable, Sendable {
    /// `YYYY-MM-DD`.
    public var day: String
    public var allowed: Bool
    public var reason: String?
  }

  public struct StrengthSwap: Codable, Hashable, Sendable {
    /// The `swap` op's option id.
    public var option: String
    public var templateID: String
    public var tss: Double
  }

  public var moveTo: [MoveTarget]
  public var rideIndoors: Allowed
  public var anotherLikeThis: Allowed
  public var strength: StrengthSwap?

  public init(moveTo: [MoveTarget] = [], rideIndoors: Allowed, anotherLikeThis: Allowed, strength: StrengthSwap? = nil) {
    self.moveTo = moveTo
    self.rideIndoors = rideIndoors
    self.anotherLikeThis = anotherLikeThis
    self.strength = strength
  }

  /// The days a move would be taken, as dates.
  public var moveDays: [Date] { moveTo.filter(\.allowed).compactMap { ISO8601.parseDay($0.day) } }
}

/// One rider intent, applied by the backend to its latest plan under the rider's lock (`POST /api/plan/ops`).
public enum PlanOp: Encodable, Hashable, Sendable {
  case move(sessionID: String, to: Date)
  case swap(sessionID: String, option: String, reason: String?)
  case undoSwap(sessionID: String)
  case anotherLikeThis(sessionID: String)
  case ease
  case makeLonger(sessionID: String)
  case moveForReadiness(sessionID: String)
  case skip(sessionID: String)
  case startBreak(BreakReason)
  case endBreak
  /// `forThisBlock`: true ends the nudges with the block, false keeps them until changed, nil keeps the ends they carry.
  case shape(TrainingBias?, forThisBlock: Bool?)
  case replanFromRides
  case swapWorkout(sessionID: String, workoutID: String)
  case schedule(workoutID: String, day: Date)
  case setVariant(sessionID: String, variant: RideVariant)
  /// Puts back what the change that made `revision` touched; refused when a later change touched it too.
  case undo(revision: Int)
  /// AthleteProfile fields by their JSON keys; `.null` clears one.
  case settings([String: JSONValue])
  case limiter(on: Bool)

  private struct Key: CodingKey {
    var stringValue: String
    var intValue: Int? { nil }
    init(_ string: String) { stringValue = string }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue: Int) { nil }
  }

  public func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: Key.self)
    func kind(_ name: String) throws { try c.encode(name, forKey: Key("kind")) }
    func session(_ id: String) throws { try c.encode(id, forKey: Key("sessionId")) }
    switch self {
    case .move(let id, let to): try kind("move"); try session(id); try c.encode(ISO8601.day(to), forKey: Key("to"))
    case .swap(let id, let option, let reason):
      try kind("swap"); try session(id); try c.encode(option, forKey: Key("option"))
      try c.encodeIfPresent(reason.map { String($0.prefix(200)) }, forKey: Key("reason"))
    case .undoSwap(let id): try kind("undoSwap"); try session(id)
    case .anotherLikeThis(let id): try kind("anotherLikeThis"); try session(id)
    case .ease: try kind("ease")
    case .makeLonger(let id): try kind("makeLonger"); try session(id)
    case .moveForReadiness(let id): try kind("moveForReadiness"); try session(id)
    case .skip(let id): try kind("skip"); try session(id)
    case .startBreak(let reason): try kind("break"); try c.encode(reason, forKey: Key("reason"))
    case .endBreak: try kind("endBreak")
    case .shape(let bias, let forThisBlock):
      try kind("shape")
      if let bias { try c.encode(bias, forKey: Key("bias")) } else { try c.encodeNil(forKey: Key("bias")) }
      try c.encodeIfPresent(forThisBlock, forKey: Key("forThisBlock"))
    case .replanFromRides: try kind("replanFromRides")
    case .swapWorkout(let id, let workout): try kind("swapWorkout"); try session(id); try c.encode(workout, forKey: Key("workoutId"))
    case .schedule(let workout, let day):
      try kind("schedule"); try c.encode(workout, forKey: Key("workoutId")); try c.encode(ISO8601.day(day), forKey: Key("day"))
    case .setVariant(let id, let variant): try kind("setVariant"); try session(id); try c.encode(variant, forKey: Key("variant"))
    case .undo(let revision): try kind("undo"); try c.encode(revision, forKey: Key("revision"))
    case .settings(let fields): try kind("settings"); try c.encode(fields, forKey: Key("fields"))
    case .limiter(let on): try kind("limiter"); try c.encode(on, forKey: Key("on"))
    }
  }
}

/// What an op answered: the new plan and what the planner said about it, or why it refused.
public enum PlanOpAnswer: Decodable, Hashable, Sendable {
  case applied(Applied)
  case refused(String)

  public struct Applied: Decodable, Hashable, Sendable {
    public var plan: PlanAnswer
    public var changed: [String]
    public var messages: [String]
    public var warnings: [String]
    public var sessionId: String?
    public var workoutId: String?
    public var days: [PlanDayChange]?
    /// "Shape my training": each reason a plan rule held a nudge back.
    public var heldBack: [String]?
    /// The sentence to show for the op, when the planner has one.
    public var notice: String?
  }

  private enum CodingKeys: String, CodingKey { case applied, reason }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    if try c.decode(Bool.self, forKey: .applied) {
      self = .applied(try Applied(from: decoder))
    } else {
      self = .refused(try c.decode(String.self, forKey: .reason))
    }
  }
}

/// What a write that replans answers: the plan when it changed, and the activity it stored.
public struct ReplanAnswer: Decodable, Sendable {
  /// The sessions the replan changed, by id.
  public var changed: [String]
  /// What the replan said it changed, for the re-plan banner.
  public var messages: [String]
  public var plan: PlanAnswer?
  public var activity: Activity?
  /// Rides an import or upload added to the history.
  public var added: Int?
  /// A ride's upload: the backend's verdict on the session it rode, nil without one.
  public var review: RideReview?
  /// A ride's upload: what it earned, as the backend worked it out.
  public var progress: ProgressMoment?
}

/// The backend's verdict on a ridden session (`SessionReviewAnswer` in `api/`).
public struct RideReview: Decodable, Hashable, Sendable {
  public var sessionId: String
  /// "asPlanned", "overdone" or "cutShort".
  public var verdict: String
  public var compliance: WorkoutCompliance?
}

extension Activity {
  /// The ride as it goes up: raw data and claims, without the verdicts only the backend decides. Segment efforts go
  /// for their ERG marks alone; the backend times them again.
  public var forUpload: Activity {
    var out = self
    out.compliance = nil
    out.sessionTSS = nil
    return out
  }
}

/// Today's planning advice from the engine: readiness's offers, weather swaps and the block's next landmark.
public struct TodayAnswer: Codable, Hashable, Sendable {
  public struct Advice: Codable, Hashable, Sendable {
    public var move: ReadinessMove?
    public var addedLoad: AddedLoadOffer?

    public init(move: ReadinessMove? = nil, addedLoad: AddedLoadOffer? = nil) {
      self.move = move
      self.addedLoad = addedLoad
    }
  }

  /// What Start offers with nothing planned today, by template id.
  public struct Unplanned: Codable, Hashable, Sendable {
    public var rideTemplateId: String
    public var strengthTemplateId: String?

    public init(rideTemplateId: String, strengthTemplateId: String? = nil) {
      self.rideTemplateId = rideTemplateId
      self.strengthTemplateId = strengthTemplateId
    }
  }

  public var date: String
  /// From the rider's load, today's check-in and the Health summaries the iPhone synced.
  public var readiness: Readiness?
  public var advice: Advice
  public var weather: [WeatherSwap]
  public var block: BlockMilestone?
  /// The FTP everything is scaled to: the rider's own, else the estimate, else the backend's default.
  public var ftp: Double?
  /// Shape your training's nudges in force this week; nil with none.
  public var activeBias: TrainingBias?
  /// Where a plan rule limited the nudges this week or ahead, each once.
  public var nudgeNotes: [String]?
  public var unplanned: Unplanned?
  /// Each planned outdoor ride of the next four days the forecast reaches, with its window's verdict.
  public var outlook: [SessionOutlook]?
  /// The training area's forecast from this hour through the next day, for the ride's world.
  public var forecast: [HourlyForecast]?
  /// The training area's name, when one was searched.
  public var areaName: String?
  /// Each Health marker against the baseline the backend keeps from the daily summaries, by kind; nil with none sent.
  public var health: [String: HealthBaseline.Reading]?

  public init(date: String, readiness: Readiness? = nil, advice: Advice = Advice(), weather: [WeatherSwap] = [],
              block: BlockMilestone? = nil, ftp: Double? = nil, activeBias: TrainingBias? = nil, nudgeNotes: [String]? = nil,
              unplanned: Unplanned? = nil, outlook: [SessionOutlook]? = nil, forecast: [HourlyForecast]? = nil,
              areaName: String? = nil, health: [String: HealthBaseline.Reading]? = nil) {
    self.date = date
    self.readiness = readiness
    self.advice = advice
    self.weather = weather
    self.block = block
    self.ftp = ftp
    self.activeBias = activeBias
    self.nudgeNotes = nudgeNotes
    self.unplanned = unplanned
    self.outlook = outlook
    self.forecast = forecast
    self.areaName = areaName
    self.health = health
  }

  /// `health` by marker kind.
  public var healthReadings: [HealthMarker.Kind: HealthBaseline.Reading] {
    Dictionary(uniqueKeysWithValues: (health ?? [:]).compactMap { key, reading in HealthMarker.Kind(rawValue: key).map { ($0, reading) } })
  }

  /// The backend's verdict on a planned outdoor ride's window; nil past the forecast or for other sessions.
  public func verdict(for sessionID: String) -> WeatherVerdict? { outlook?.first { $0.sessionId == sessionID }?.verdict }
}

public struct SessionOutlook: Codable, Hashable, Sendable {
  public var sessionId: String
  public var verdict: WeatherVerdict

  public init(sessionId: String, verdict: WeatherVerdict) {
    self.sessionId = sessionId
    self.verdict = verdict
  }
}

/// Low readiness on a quality day: where the session would move (nil when today only eases), offered, never done unasked.
public struct ReadinessMove: Codable, Hashable, Sendable {
  public var sessionId: String
  /// `YYYY-MM-DD`.
  public var day: String?
  public var message: String
}

/// A fresh "Great" day: today's easy ride a step longer, offered, never added unasked.
public struct AddedLoadOffer: Codable, Hashable, Sendable {
  public var sessionId: String
  public var templateId: String
  public var extraMinutes: Int
  public var message: String
}

/// An outdoor session the forecast rules out, why, and the one-tap alternatives.
public struct WeatherSwap: Codable, Hashable, Sendable {
  public var sessionId: String
  public var reason: String
  public var verdict: WeatherVerdict
  public var options: [SwapOption]
}

extension ZephyrAPI {
  public func profile() async throws -> ProfileAnswer { try await get("api/profile") }

  /// Fields that don't replan (the Garage's look, the FTP prediction log), last write wins per field.
  public func patchProfile(_ fields: [String: JSONValue], at date: Date) async throws -> ProfileAnswer {
    struct Field: Encodable { var value: JSONValue; var updatedAt: Double }
    struct Body: Encodable { var fields: [String: Field] }
    let stamp = (date.timeIntervalSince1970 * 1000).rounded()
    return try await send("PATCH", "api/profile", body: Body(fields: fields.mapValues { Field(value: $0, updatedAt: stamp) }))
  }

  public func plan() async throws -> PlanAnswer { try await get("api/plan") }

  public func planOp(_ op: PlanOp, id: String = UUID().uuidString, baseRevision: Int) async throws -> PlanOpAnswer {
    struct Body: Encodable { var opId: String; var baseRevision: Int; var op: PlanOp }
    return try await send("POST", "api/plan/ops", body: Body(opId: id, baseRevision: baseRevision, op: op))
  }

  public func previewSwap(sessionID: String, workoutID: String) async throws -> CustomSwapPreview {
    struct Body: Encodable { var sessionId: String; var workoutId: String }
    return try await send("POST", "api/plan/preview", body: Body(sessionId: sessionID, workoutId: workoutID))
  }

  public func today() async throws -> TodayAnswer { try await get("api/today") }

  /// The first plan (or a fresh one) from the rider's answers: AthleteProfile fields by their JSON keys, and the training
  /// area weather swaps read, which the backend keeps only to about 11 km.
  public func onboard(_ profile: [String: JSONValue], timeZone: String, area: TrainingArea?) async throws -> ReplanAnswer {
    struct Body: Encodable { var profile: [String: JSONValue]; var timeZone: String; var trainingArea: TrainingArea? }
    return try await send("POST", "api/onboarding", body: Body(profile: profile, timeZone: timeZone, trainingArea: area))
  }

  /// Places by name for the training area (`GET /api/places`), already rounded to about 10 km by the backend.
  public func places(named query: String) async throws -> [PlaceMatch] {
    struct Answer: Decodable { var places: [PlaceMatch] }
    let q = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
    let answer: Answer = try await get("api/places?q=\(q)")
    return answer.places
  }

  public func checkIn(on day: Date, feeling: Feeling?, soreness: Soreness?) async throws -> ReplanAnswer {
    struct Answers: Encodable { var feeling: Int?; var soreness: Int? }
    struct Body: Encodable { var date: String; var answers: Answers }
    return try await send("POST", "api/checkins",
                          body: Body(date: ISO8601.day(day), answers: Answers(feeling: feeling?.rawValue, soreness: soreness?.rawValue)))
  }

  /// The rider's history without per-second streams, oldest first.
  public func activities() async throws -> [Activity] {
    struct Response: Decodable { var activities: [Activity] }
    let response: Response = try await get("api/activities")
    return response.activities
  }

  /// A ride recorded or imported on this device: its streams and what it rode. The backend scores and judges it and
  /// replans, so the ride's own compliance, session load and segment times are provisional.
  public func putActivity(_ activity: Activity) async throws -> ReplanAnswer {
    struct Body: Encodable { var activity: Activity }
    return try await send("PUT", "api/activities/\(Self.pathComponent(activity.id))", body: Body(activity: activity.forUpload))
  }

  public func rateActivity(id: String, rpe: Int) async throws -> ReplanAnswer {
    struct Body: Encodable { var sessionRPE: Int }
    return try await send("PATCH", "api/activities/\(Self.pathComponent(id))", body: Body(sessionRPE: rpe))
  }

  public func deleteActivity(id: String) async throws -> ReplanAnswer {
    try await send("DELETE", "api/activities/\(Self.pathComponent(id))", body: Optional<Int>.none)
  }

  public func putStrength(_ log: StrengthLog, sessionID: String?) async throws -> ReplanAnswer {
    struct Body: Encodable { var log: StrengthLog; var sessionId: String? }
    return try await send("PUT", "api/strength/\(Self.pathComponent(log.id))", body: Body(log: log, sessionId: sessionID))
  }

  /// Pulls a connected provider's rides since `after` into the history; the backend scores them and replans.
  public func importRides(_ provider: ProviderID, after: Date) async throws -> ReplanAnswer {
    struct Body: Encodable { var after: Int }
    return try await send("POST", "api/providers/\(provider.rawValue)/import", body: Body(after: max(0, Int(after.timeIntervalSince1970))))
  }

  public func customWorkouts() async throws -> [CustomWorkout] {
    struct Response: Decodable { var workouts: [CustomWorkout] }
    let response: Response = try await get("api/workouts")
    return response.workouts
  }

  public func putCustomWorkout(_ workout: CustomWorkout) async throws -> CustomWorkout {
    struct Body: Encodable { var name: String; var notation: String; var notes: String }
    return try await send("PUT", "api/workouts/\(Self.pathComponent(workout.id))",
                          body: Body(name: workout.name, notation: workout.notation, notes: workout.notes))
  }

  /// A draft in the builder, read and expanded by the backend: from the builder's blocks, or from notation to edit.
  public func previewWorkout(name: String, blocks: [WorkoutBlock]) async throws -> WorkoutPreview {
    struct Body: Encodable { var name: String; var blocks: [WorkoutBlock] }
    return try await send("POST", "api/workouts/preview", body: Body(name: name.isEmpty ? "Draft" : name, blocks: blocks))
  }

  public func previewWorkout(name: String, notation: String) async throws -> WorkoutPreview {
    struct Body: Encodable { var name: String; var notation: String }
    return try await send("POST", "api/workouts/preview", body: Body(name: name.isEmpty ? "Draft" : name, notation: notation))
  }

  public func deleteCustomWorkout(id: String) async throws {
    struct Done: Decodable {}
    let _: Done = try await send("DELETE", "api/workouts/\(Self.pathComponent(id))", body: Optional<Int>.none)
  }

  static func pathComponent(_ id: String) -> String {
    id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.subtracting(CharacterSet(charactersIn: "/"))) ?? id
  }
}

extension AthleteProfile {
  /// Fields the backend derives itself (check-ins, soreness and health come from their own records).
  public static let derivedKeys: Set<String> = ["checkIns", "soreness", "health", "updatedAt"]

  /// The profile as JSON fields, by key, for onboarding and settings ops.
  public func jsonFields() throws -> [String: JSONValue] {
    guard case .object(let fields) = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder.zephyr.encode(self)) else { return [:] }
    return fields.filter { !Self.derivedKeys.contains($0.key) }
  }

  /// The fields that differ from `old`, with `.null` for ones cleared.
  public func changedFields(since old: AthleteProfile) throws -> [String: JSONValue] {
    let before = try old.jsonFields()
    let after = try jsonFields()
    var changed: [String: JSONValue] = [:]
    for key in Set(before.keys).union(after.keys) where before[key] != after[key] {
      changed[key] = after[key] ?? .null
    }
    return changed
  }

  /// This profile with a settings op's fields applied, as the backend applies them; `.null` clears one.
  public func applying(_ fields: [String: JSONValue]) throws -> AthleteProfile {
    guard case .object(var all) = try JSONDecoder().decode(JSONValue.self, from: JSONEncoder.zephyr.encode(self)) else { return self }
    for (key, value) in fields { all[key] = value == .null ? nil : value }
    return try JSONDecoder.zephyr.decode(AthleteProfile.self, from: JSONEncoder.zephyr.encode(JSONValue.object(all)))
  }
}

/// One day of Health reduced to its summary; raw samples never leave the phone (`PUT /api/health/days`).
public struct HealthDay: Codable, Hashable, Sendable {
  /// `YYYY-MM-DD`.
  public var date: String
  public var hrvMs: Double?
  public var restingHr: Double?
  public var sleepS: Double?

  public init(date: String, hrvMs: Double?, restingHr: Double?, sleepS: Double?) {
    self.date = date
    self.hrvMs = hrvMs
    self.restingHr = restingHr
    self.sleepS = sleepS
  }

  private enum CodingKeys: String, CodingKey { case date, hrvMs, restingHr, sleepS }

  // Every key present, null when there's no reading: the backend refuses anything else.
  public func encode(to encoder: Encoder) throws {
    var c = encoder.container(keyedBy: CodingKeys.self)
    try c.encode(date, forKey: .date)
    try c.encode(hrvMs, forKey: .hrvMs)
    try c.encode(restingHr, forKey: .restingHr)
    try c.encode(sleepS, forKey: .sleepS)
  }

  /// Each day's mean HRV (from `hrvSource` when one is picked) and resting heart rate, and its night's sleep.
  public static func days(from readings: HealthReadings, hrvSource: String? = nil, calendar: Calendar = .training) -> [HealthDay] {
    func means(_ samples: [HealthSample]) -> [String: Double] {
      Dictionary(grouping: samples) { ISO8601.day($0.date, calendar: calendar) }.mapValues { $0.map(\.value).reduce(0, +) / Double($0.count) }
    }
    let hrv = means(readings.hrv.filter { hrvSource == nil || $0.source == hrvSource })
    let resting = means(readings.restingHeartRate)
    let sleep = Dictionary(readings.sleep.map { (ISO8601.day($0.date, calendar: calendar), $0.asleep) }) { first, _ in first }
    return Set(hrv.keys).union(resting.keys).union(sleep.keys).sorted().map {
      HealthDay(date: $0, hrvMs: hrv[$0], restingHr: resting[$0], sleepS: sleep[$0])
    }
  }
}

extension ZephyrAPI {
  public func putHealthDays(_ days: [HealthDay]) async throws {
    struct Body: Encodable { var days: [HealthDay] }
    struct Accepted: Decodable { var accepted: Int }
    let _: Accepted = try await send("PUT", "api/health/days", body: Body(days: Array(days.suffix(400))))
  }

  /// Health turned off: the backend forgets every summary sent.
  public func deleteHealthDays() async throws {
    struct Done: Decodable {}
    let _: Done = try await send("DELETE", "api/health/days", body: Optional<Int>.none)
  }
}

extension ZephyrAPI {
  /// One cycle of a template rider's plan for `focus` at `hours` a week, from this week; public, for browsing signed out.
  public func samplePlan(focus: TrainingFocus, hours: Double, timeZone: TimeZone = Calendar.training.timeZone) async throws -> TrainingPlan {
    struct Sample: Decodable { var plan: TrainingPlan }
    struct Response: Decodable { var plans: [Sample] }
    let zone = timeZone.identifier.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "UTC"
    let response: Response = try await get("api/sample-plans?focus=\(focus.rawValue)&hours=\(hours)&tz=\(zone)", authenticated: false)
    guard let plan = response.plans.first?.plan else { throw APIError.badResponse }
    return plan
  }
}
