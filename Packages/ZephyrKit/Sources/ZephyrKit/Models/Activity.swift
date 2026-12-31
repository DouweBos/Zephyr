import Foundation

/// Where a completed activity came from. The planner never looks at it; it's for display and de-duplication.
public enum ActivitySourceKind: String, Codable, CaseIterable, Sendable {
  case strava, garmin, zwift, intervals, zephyr, manual

  public var title: String {
    switch self {
    case .strava: "Strava"
    case .garmin: "Garmin Connect"
    case .zwift: "Zwift"
    case .intervals: "intervals.icu"
    case .zephyr: "Zephyr"
    case .manual: "Manual"
    }
  }
}

public enum Sport: String, Codable, Sendable {
  case ride, virtualRide, strength, other

  public var isRide: Bool { self == .ride || self == .virtualRide }
}

/// Per-second streams. Arrays share `time`'s length when present.
public struct ActivityStreams: Codable, Hashable, Sendable {
  public var time: [Int]
  public var power: [Double]?
  public var heartRate: [Double]?
  public var cadence: [Double]?
  public var latlng: [[Double]]?
  /// Metres ridden so far and height above sea level, from Zephyr Ride.
  public var distance: [Double]?
  public var altitude: [Double]?

  public init(time: [Int], power: [Double]? = nil, heartRate: [Double]? = nil, cadence: [Double]? = nil, latlng: [[Double]]? = nil,
              distance: [Double]? = nil, altitude: [Double]? = nil) {
    self.time = time
    self.power = power
    self.heartRate = heartRate
    self.cadence = cadence
    self.latlng = latlng
    self.distance = distance
    self.altitude = altitude
  }
}

public struct Lap: Codable, Hashable, Sendable {
  public var startSec: Int
  public var durationSec: Int
  public var avgPower: Double?
  public var avgHeartRate: Double?

  public init(startSec: Int, durationSec: Int, avgPower: Double? = nil, avgHeartRate: Double? = nil) {
    self.startSec = startSec
    self.durationSec = durationSec
    self.avgPower = avgPower
    self.avgHeartRate = avgHeartRate
  }
}

/// One completed workout, from any source, in one shape. Mirrors the Worker's normalized `Activity` JSON.
public struct Activity: Codable, Hashable, Sendable, Identifiable {
  public var id: String
  public var source: ActivitySourceKind
  public var externalId: String?
  public var name: String
  public var sport: Sport
  public var startDate: Date
  public var durationSec: Int
  public var movingSec: Int?
  public var distanceM: Double?
  public var elevationM: Double?
  public var avgPower: Double?
  public var normalizedPower: Double?
  public var avgHeartRate: Double?
  public var maxHeartRate: Double?
  public var avgCadence: Double?
  public var kilojoules: Double?
  public var streams: ActivityStreams?
  public var laps: [Lap]
  /// Training stress, filled in on import from power, heart rate or the strength log.
  public var tss: Double?
  /// Best average power per duration in seconds, so the power curve never needs the streams again.
  public var meanMax: [Int: Double]?
  /// Strength activities carry their log.
  public var strength: StrengthLog?
  /// The planned session this completed, when it matched one.
  public var plannedSessionID: String?
  /// Segments ridden in Zephyr Ride, in the order finished. The backend's once uploaded; the ride's own are provisional.
  public var segmentEfforts: [SegmentEffort]?
  /// The load of the part ridden for the planned session, when the ride was more than that part (a free ride before or
  /// after a workout started or dropped mid-ride). The backend's once uploaded; the ride's own is provisional and not sent.
  public var sessionTSS: Double?
  /// How the planned workout was followed, interval by interval. The backend's once uploaded; the ride's own is provisional.
  public var compliance: WorkoutCompliance?
  /// The Zephyr Ride route it was ridden on, for its badge; nil riding free or off Zephyr. The backend checks it.
  public var routeID: String?
  /// Route metres the ride started at, so the backend can lay the ride on its route.
  public var routeStartM: Double?
  /// The workout ridden in Zephyr, planned or picked from the Library; it tells a test ride from any other.
  public var workoutID: String?
  /// The Garage frame and wheels a Zephyr ride was ridden on; the backend keeps it only for items the rider owned.
  public var bike: Bike?
  /// The Zephyr Ride event it was ridden in, and how it went.
  public var eventResult: EventResult?
  /// Zephyr Ride's virtual gears: each second the gear changed, from the first second it set the trainer.
  public var gearChanges: [GearChange]?
  /// What supplied the power of a ride recorded in Zephyr: the trainer or a power meter.
  public var powerSource: PowerSource?
  /// The trainer and sensors it was recorded with in Zephyr; their names go in its FIT file.
  public var devices: [RideDevice]?
  /// The rider's effort rating for a ride (1–10, session RPE); calibrates their RPE-to-TSS mapping.
  public var sessionRPE: Double?
  /// Who sees the ride, as Zephyr Ride's save step set it; nil is public.
  public var visibility: ActivityVisibility?
  /// The gallery stills the rider kept, as their moments; the pictures stay on the device.
  public var stills: [RideMoment]?

  public init(
    id: String, source: ActivitySourceKind, externalId: String? = nil, name: String, sport: Sport, startDate: Date,
    durationSec: Int, movingSec: Int? = nil, distanceM: Double? = nil, elevationM: Double? = nil, avgPower: Double? = nil,
    normalizedPower: Double? = nil, avgHeartRate: Double? = nil, maxHeartRate: Double? = nil, avgCadence: Double? = nil,
    kilojoules: Double? = nil, streams: ActivityStreams? = nil, laps: [Lap] = [], tss: Double? = nil,
    meanMax: [Int: Double]? = nil, strength: StrengthLog? = nil, plannedSessionID: String? = nil,
    segmentEfforts: [SegmentEffort]? = nil, sessionTSS: Double? = nil, compliance: WorkoutCompliance? = nil, routeID: String? = nil,
    workoutID: String? = nil, eventResult: EventResult? = nil
  ) {
    self.id = id
    self.source = source
    self.externalId = externalId
    self.name = name
    self.sport = sport
    self.startDate = startDate
    self.durationSec = durationSec
    self.movingSec = movingSec
    self.distanceM = distanceM
    self.elevationM = elevationM
    self.avgPower = avgPower
    self.normalizedPower = normalizedPower
    self.avgHeartRate = avgHeartRate
    self.maxHeartRate = maxHeartRate
    self.avgCadence = avgCadence
    self.kilojoules = kilojoules
    self.streams = streams
    self.laps = laps
    self.tss = tss
    self.meanMax = meanMax
    self.strength = strength
    self.plannedSessionID = plannedSessionID
    self.segmentEfforts = segmentEfforts
    self.sessionTSS = sessionTSS
    self.compliance = compliance
    self.routeID = routeID
    self.workoutID = workoutID
    self.eventResult = eventResult
  }

  private enum CodingKeys: String, CodingKey {
    case id, source, externalId, name, sport, startDate, durationSec, movingSec, distanceM, elevationM, avgPower
    case normalizedPower, avgHeartRate, maxHeartRate, avgCadence, kilojoules, streams, laps, tss, meanMax, strength
    case plannedSessionID, segmentEfforts, sessionTSS, compliance, routeID, routeStartM, workoutID, eventResult, gearChanges
    case powerSource, sessionRPE, devices, visibility, stills, bike
  }

  /// A ride's Garage frame and wheels, by the shop's ids.
  public struct Bike: Codable, Hashable, Sendable {
    public let frame: String
    public let wheels: String

    public init(frame: String, wheels: String) {
      self.frame = frame
      self.wheels = wheels
    }
  }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    id = try c.decode(String.self, forKey: .id)
    source = try c.decode(ActivitySourceKind.self, forKey: .source)
    externalId = try c.decodeIfPresent(String.self, forKey: .externalId)
    name = try c.decode(String.self, forKey: .name)
    sport = try c.decodeIfPresent(Sport.self, forKey: .sport) ?? .other
    startDate = try c.decode(Date.self, forKey: .startDate)
    durationSec = try c.decode(Int.self, forKey: .durationSec)
    movingSec = try c.decodeIfPresent(Int.self, forKey: .movingSec)
    distanceM = try c.decodeIfPresent(Double.self, forKey: .distanceM)
    elevationM = try c.decodeIfPresent(Double.self, forKey: .elevationM)
    avgPower = try c.decodeIfPresent(Double.self, forKey: .avgPower)
    normalizedPower = try c.decodeIfPresent(Double.self, forKey: .normalizedPower)
    avgHeartRate = try c.decodeIfPresent(Double.self, forKey: .avgHeartRate)
    maxHeartRate = try c.decodeIfPresent(Double.self, forKey: .maxHeartRate)
    avgCadence = try c.decodeIfPresent(Double.self, forKey: .avgCadence)
    kilojoules = try c.decodeIfPresent(Double.self, forKey: .kilojoules)
    streams = try c.decodeIfPresent(ActivityStreams.self, forKey: .streams)
    laps = try c.decodeIfPresent([Lap].self, forKey: .laps) ?? []
    tss = try c.decodeIfPresent(Double.self, forKey: .tss)
    meanMax = try c.decodeIfPresent([Int: Double].self, forKey: .meanMax)
    strength = try c.decodeIfPresent(StrengthLog.self, forKey: .strength)
    plannedSessionID = try c.decodeIfPresent(String.self, forKey: .plannedSessionID)
    segmentEfforts = try c.decodeIfPresent([SegmentEffort].self, forKey: .segmentEfforts)
    sessionTSS = try c.decodeIfPresent(Double.self, forKey: .sessionTSS)
    compliance = try c.decodeIfPresent(WorkoutCompliance.self, forKey: .compliance)
    routeID = try c.decodeIfPresent(String.self, forKey: .routeID)
    routeStartM = try c.decodeIfPresent(Double.self, forKey: .routeStartM)
    workoutID = try c.decodeIfPresent(String.self, forKey: .workoutID)
    eventResult = try c.decodeIfPresent(EventResult.self, forKey: .eventResult)
    gearChanges = try c.decodeIfPresent([GearChange].self, forKey: .gearChanges)
    powerSource = try c.decodeIfPresent(PowerSource.self, forKey: .powerSource)
    devices = try c.decodeIfPresent([RideDevice].self, forKey: .devices)
    sessionRPE = try c.decodeIfPresent(Double.self, forKey: .sessionRPE)
    visibility = try c.decodeIfPresent(ActivityVisibility.self, forKey: .visibility)
    stills = try c.decodeIfPresent([RideMoment].self, forKey: .stills)
    bike = try c.decodeIfPresent(Bike.self, forKey: .bike)
  }

  public var endDate: Date { startDate.addingTimeInterval(TimeInterval(durationSec)) }
  public var hasPower: Bool { (streams?.power?.isEmpty == false) || avgPower != nil || meanMax != nil }

  /// The activity on Strava, for its "View on Strava" link; only rides that came from Strava have one.
  public var stravaURL: URL? {
    guard source == .strava, let externalId, !externalId.isEmpty, externalId.allSatisfy(\.isNumber) else { return nil }
    return URL(string: "https://www.strava.com/activities/\(externalId)")
  }
}

/// A virtual gear shifted into, at a second of the ride.
nonisolated public struct GearChange: Codable, Hashable, Sendable {
  public var second: Int
  public var gear: Int

  public init(second: Int, gear: Int) {
    self.second = second
    self.gear = gear
  }
}

extension JSONDecoder {
  /// Dates as ISO 8601 with or without fractional seconds, the way the Worker and providers send them.
  public static var zephyr: JSONDecoder {
    let decoder = JSONDecoder()
    decoder.dateDecodingStrategy = .custom { decoder in
      let string = try decoder.singleValueContainer().decode(String.self)
      if let date = ISO8601.parse(string) { return date }
      throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Bad date \(string)"))
    }
    return decoder
  }
}

extension JSONEncoder {
  public static var zephyr: JSONEncoder {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .custom { date, encoder in
      var container = encoder.singleValueContainer()
      try container.encode(ISO8601.format(date))
    }
    encoder.outputFormatting = [.sortedKeys]
    return encoder
  }
}

public enum ISO8601 {
  public static func parse(_ string: String) -> Date? {
    if let date = try? Date(string, strategy: .iso8601) { return date }
    let fractional = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    return try? Date(string, strategy: fractional)
  }

  public static func format(_ date: Date) -> String {
    date.formatted(.iso8601)
  }

  /// `YYYY-MM-DD` in the training calendar's time zone.
  public static func day(_ date: Date, calendar: Calendar = .training) -> String {
    let c = calendar.dateComponents([.year, .month, .day], from: date)
    return String(format: "%04d-%02d-%02d", c.year ?? 0, c.month ?? 0, c.day ?? 0)
  }

  /// The start of a `YYYY-MM-DD` day in the training calendar.
  public static func parseDay(_ string: String, calendar: Calendar = .training) -> Date? {
    let parts = string.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3 else { return nil }
    return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
  }
}

/// Who sees a saved ride: the rider alone, or the world's riders as well.
public enum ActivityVisibility: String, Codable, Hashable, Sendable, CaseIterable {
  case `public`, `private`

  public var title: String { self == .public ? "Public" : "Private" }
}
