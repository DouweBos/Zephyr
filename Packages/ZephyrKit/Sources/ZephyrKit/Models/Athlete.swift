import Foundation

/// What the athlete wants to get better at. There is no event: the focus shifts which intensity sessions the planner
/// picks; the two on-ramps (getting started, getting back into it) also plan fewer, gentler ones from a lower load.
public enum TrainingFocus: String, Codable, CaseIterable, Sendable, Identifiable {
  case gettingStarted, comeback, allRound, climbing, sprint, endurance

  /// New to structured training, or returning after a break: fewer and gentler quality sessions.
  public var isOnRamp: Bool { self == .gettingStarted || self == .comeback }

  public var id: String { rawValue }

  public var title: String {
    switch self {
    case .gettingStarted: "Get started"
    case .comeback: "Get back into it"
    case .allRound: "All-round"
    case .climbing: "Climbing"
    case .sprint: "Sprint"
    case .endurance: "Endurance"
    }
  }

  public var summary: String {
    switch self {
    case .gettingStarted: "New to structured training: mostly easy riding, one steady session a week."
    case .comeback: "Back after a break: rebuild the base, then bring the hard sessions back."
    case .allRound: "A bit of everything: threshold, VO2max and long rides."
    case .climbing: "Long sustained efforts around threshold and sweet spot."
    case .sprint: "Short, maximal efforts on top of a solid base."
    case .endurance: "Long rides, tempo and fatigue resistance."
    }
  }

  public var symbol: String {
    switch self {
    case .gettingStarted: "figure.outdoor.cycle"
    case .comeback: "arrow.uturn.up"
    case .allRound: "circle.hexagongrid"
    case .climbing: "mountain.2"
    case .sprint: "bolt"
    case .endurance: "road.lanes"
    }
  }
}

/// What strength sessions can use.
public enum Equipment: String, Codable, CaseIterable, Sendable, Identifiable {
  case gym, home, none

  public var id: String { rawValue }

  /// Where the rider does strength, as Settings and onboarding ask it.
  public var title: String {
    switch self {
    case .gym: "Gym"
    case .home: "Home"
    case .none: "Bodyweight"
    }
  }

  public var detail: String {
    switch self {
    case .gym: "Barbell, machines and cables."
    case .home: "Dumbbells or a kettlebell."
    case .none: "No equipment: bodyweight and tempo."
    }
  }
}

/// ISO weekday, Monday first, the way training weeks are laid out.
public enum Weekday: Int, Codable, CaseIterable, Sendable, Identifiable, Comparable {
  case monday = 1, tuesday, wednesday, thursday, friday, saturday, sunday

  public var id: Int { rawValue }

  public static func < (lhs: Weekday, rhs: Weekday) -> Bool { lhs.rawValue < rhs.rawValue }

  public var shortTitle: String {
    ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"][rawValue - 1]
  }

  public var title: String {
    ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"][rawValue - 1]
  }

  public init(date: Date, calendar: Calendar = .training) {
    // Calendar weekday: 1 = Sunday.
    let weekday = calendar.component(.weekday, from: date)
    self = Weekday(rawValue: weekday == 1 ? 7 : weekday - 1) ?? .monday
  }
}

/// The rider's sex, for reference tables that differ by it.
public enum Sex: String, Codable, CaseIterable, Sendable, Identifiable {
  case female, male

  public var id: String { rawValue }
  public var title: String { self == .female ? "Female" : "Male" }
}

/// Everything the planner needs to know about the rider.
public struct AthleteProfile: Codable, Hashable, Sendable {
  public var name: String
  public var focus: TrainingFocus
  /// Hours per week the rider wants to train, strength included.
  public var weeklyHours: Double
  /// Minutes available per weekday; 0 is a rest day.
  public var availability: [Weekday: Int]
  /// When the rider trains on each weekday, in minutes after midnight; a day without one stays all day in the calendar.
  public var trainingTimes: [Weekday: Int]?
  public var equipment: Equipment
  public var hasSmartTrainer: Bool
  public var weightKg: Double
  /// Picks the rider profile's reference table; nil reads against the men's.
  public var sex: Sex?
  /// Set by the rider; nil means use the estimate from the power curve.
  public var ftpOverride: Double?
  /// When the rider (or a test) last set `ftpOverride`; nil when unknown.
  public var ftpSetAt: Date?
  public var maxHeartRate: Int
  public var restingHeartRate: Int
  /// Strength sessions per week in base phases (1 or 2); 0 is opted out, and nothing plans or offers strength.
  public var strengthPerWeek: Int
  public var weather: WeatherThresholds
  /// Whether the plan schedules fitness tests; nil (profiles saved before tests existed) means yes.
  public var plansTests: Bool?
  /// Measured or test-derived lactate threshold heart rate; nil falls back to 90% of max.
  public var thresholdHeartRateOverride: Int?
  /// Fatigue time constant in days (4–12); nil means the conventional 7.
  public var fatigueDays: Double?
  /// How the rider felt, by day (`YYYY-MM-DD`, 1 awful to 5 great). Kept in the profile so it syncs; pruned to two weeks.
  public var checkIns: [String: Int]?
  /// Spells off the bike the rider checked in (sick, injured, travelling): the plan pauses through them and eases back
  /// in after, and readiness leaves their days out of its baselines. Ended ones are kept six weeks.
  public var breaks: [PlanBreak]?
  /// Get back into it: how long the rider was off before coming back; nil plans the middle of the range.
  public var comebackBreak: ComebackBreak?
  /// Health markers against the rider's baseline, by day, from the iPhone; a daily summary, never raw readings. Two weeks.
  public var health: [String: [HealthMarker]]?
  /// How sore the rider's legs were, by day (1 not sore to 4 very sore), answered beside the check-in. Two weeks.
  public var soreness: [String: Int]?
  /// FTP predictions, one a week, each checked against the eFTP when its day comes; tunes later predictions.
  public var ftpPredictions: [FTPPredictionRecord]?
  /// VO2max workout families the rider rides at maximal sustainable effort instead of the % target; nil rides them all
  /// to target.
  public var maxSustainableFamilies: [String]?
  /// The rider's own RPE-to-TSS mapping, fitted from rated rides with power; nil scores RPE conventionally.
  public var rpeCalibration: RPECalibration?
  /// How the rider looks in Zephyr Ride (the Garage); nil until they choose.
  public var look: RiderLook?
  /// The rider's nudges on their plan ("more threshold", "easier VO2max"); nil plans as the focus has it.
  public var trainingBias: TrainingBias?
  /// "Train my limiter": leans quality sessions one step towards the rider profile's limiter; nil is off.
  public var trainsLimiter: Bool?
  /// The focus that limiter trains, kept current by the app from the rider profile; nil while it's unknown.
  public var limiterFocus: NudgeFocus?
  /// "Train my limiter" runs for the block it was turned on in: weeks starting on or after this day plan without it.
  public var limiterUntil: Date?
  /// Set when "Train my limiter" switched itself off at a block's end, so the rider sees why; cleared by the toggle.
  public var limiterEnded: Bool?
  public var updatedAt: Date

  public init(
    name: String = "Rider",
    focus: TrainingFocus = .allRound,
    weeklyHours: Double = 8,
    availability: [Weekday: Int] = AthleteProfile.defaultAvailability,
    equipment: Equipment = .home,
    hasSmartTrainer: Bool = true,
    weightKg: Double = 72,
    ftpOverride: Double? = nil,
    maxHeartRate: Int = 188,
    restingHeartRate: Int = 52,
    strengthPerWeek: Int = 2,
    weather: WeatherThresholds = .init(),
    updatedAt: Date = .now
  ) {
    self.name = name
    self.focus = focus
    self.weeklyHours = weeklyHours
    self.availability = availability
    self.equipment = equipment
    self.hasSmartTrainer = hasSmartTrainer
    self.weightKg = weightKg
    self.ftpOverride = ftpOverride
    self.maxHeartRate = maxHeartRate
    self.restingHeartRate = restingHeartRate
    self.strengthPerWeek = strengthPerWeek
    self.weather = weather
    self.updatedAt = updatedAt
  }

  public static let defaultAvailability: [Weekday: Int] = [
    .monday: 0, .tuesday: 75, .wednesday: 60, .thursday: 75, .friday: 45, .saturday: 180, .sunday: 150,
  ]

  public func minutes(on day: Weekday) -> Int { availability[day] ?? 0 }

  /// Minutes after midnight the rider starts training that day, if they set one.
  public func trainingTime(on day: Weekday) -> Int? { trainingTimes?[day] }

  public var includesTests: Bool { plansTests ?? true }

  /// The limiter's focus a week starting on `weekStart` leans towards: none when off or past its block.
  public func limiter(on weekStart: Date) -> NudgeFocus? {
    guard trainsLimiter == true else { return nil }
    if let limiterUntil, weekStart >= limiterUntil { return nil }
    return limiterFocus
  }

  /// Turns "Train my limiter" off once its block is over, with the note; returns whether it did.
  @discardableResult
  public mutating func endLimiterIfBlockOver(today: Date) -> Bool {
    guard trainsLimiter == true, let limiterUntil, today >= limiterUntil else { return false }
    trainsLimiter = nil
    limiterFocus = nil
    self.limiterUntil = nil
    limiterEnded = true
    return true
  }

  /// Lactate threshold heart rate, estimated from max HR when there's nothing better.
  public var thresholdHeartRate: Double { thresholdHeartRateOverride.map(Double.init) ?? Double(maxHeartRate) * 0.9 }

  public var fatigueTimeConstant: Double { min(max(fatigueDays ?? FitnessModel.fatigueDays, 4), 12) }

  public func feeling(on date: Date, calendar: Calendar = .training) -> Feeling? {
    checkIns?[ISO8601.day(date, calendar: calendar)].flatMap(Feeling.init(rawValue:))
  }

  /// Records today's check-in and drops ones older than two weeks.
  public mutating func checkIn(_ feeling: Feeling, on date: Date, calendar: Calendar = .training) {
    var all = checkIns ?? [:]
    all[ISO8601.day(date, calendar: calendar)] = feeling.rawValue
    let cutoff = ISO8601.day(calendar.date(byAdding: .day, value: -14, to: date) ?? date, calendar: calendar)
    checkIns = all.filter { $0.key >= cutoff }
  }

  public func soreness(on date: Date, calendar: Calendar = .training) -> Soreness? {
    soreness?[ISO8601.day(date, calendar: calendar)].flatMap(Soreness.init(rawValue:))
  }

  /// Records today's soreness answer and drops ones older than two weeks.
  public mutating func recordSoreness(_ answer: Soreness, on date: Date, calendar: Calendar = .training) {
    var all = soreness ?? [:]
    all[ISO8601.day(date, calendar: calendar)] = answer.rawValue
    let cutoff = ISO8601.day(calendar.date(byAdding: .day, value: -14, to: date) ?? date, calendar: calendar)
    soreness = all.filter { $0.key >= cutoff }
  }

  public func healthMarkers(on date: Date, calendar: Calendar = .training) -> [HealthMarker] {
    health?[ISO8601.day(date, calendar: calendar)] ?? []
  }

  /// Records today's health markers and drops days older than two weeks; no markers clears today. Returns whether it changed.
  @discardableResult
  public mutating func recordHealth(_ markers: [HealthMarker], on date: Date, calendar: Calendar = .training) -> Bool {
    let day = ISO8601.day(date, calendar: calendar)
    let cutoff = ISO8601.day(calendar.date(byAdding: .day, value: -14, to: date) ?? date, calendar: calendar)
    var all = (health ?? [:]).filter { $0.key >= cutoff }
    all[day] = markers.isEmpty ? nil : markers
    let next = all.isEmpty ? nil : all
    guard next != health else { return false }
    health = next
    return true
  }
}

extension Calendar {
  /// Gregorian, Monday-first, in the device's time zone: the calendar every week in Zephyr is laid out on.
  public static var training: Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.firstWeekday = 2
    calendar.minimumDaysInFirstWeek = 4
    return calendar
  }

  public func startOfWeek(for date: Date) -> Date {
    let comps = dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
    return self.date(from: comps).map { startOfDay(for: $0) } ?? startOfDay(for: date)
  }

  public func days(from start: Date, to end: Date) -> Int {
    dateComponents([.day], from: startOfDay(for: start), to: startOfDay(for: end)).day ?? 0
  }
}

// Encodes availability as `{"1": 60}` instead of a flat key/value array.
extension Weekday: CodingKeyRepresentable {}
extension Equipment: CodingKeyRepresentable {}

extension AthleteProfile {
  /// The most strength sessions a week the planner fits.
  public static let maxStrengthPerWeek = 2

  /// Opted in to strength training.
  public var plansStrength: Bool { strengthPerWeek > 0 }

  /// Turns strength training on, at `count` a week, or off.
  public mutating func setStrength(_ on: Bool, count: Int = AthleteProfile.maxStrengthPerWeek) {
    strengthPerWeek = on ? min(max(count, 1), Self.maxStrengthPerWeek) : 0
  }
}
