import Foundation

/// What the Mac tells a phone driving its Zephyr Ride: the live numbers and what the rider can do next.
nonisolated public struct RideRemoteStatus: Codable, Hashable, Sendable {
  public enum Phase: String, Codable, Sendable { case ready, riding, paused, finished }

  public var title: String
  public var phase: Phase
  public var power: Int?
  public var heartRate: Int?
  public var cadence: Int?
  /// km/h.
  public var speed: Double
  /// Metres ridden.
  public var distance: Double
  public var elapsedSec: Int
  public var grade: Double
  public var interval: Interval?
  public var junction: Junction?
  public var isErg: Bool
  /// The riders nearest you, front to back, and your share of drag saved in their draft.
  public var riders: [GroupStanding]?
  public var draft: Double?
  /// Riding with a pace partner: "In <name>'s group", or how far off they are and whether they're waiting for you.
  public var partner: PacePartnerStatus?
  /// Your pass of a segment under way, the last one finished (while the Mac shows it) and the next one ahead.
  public var segment: SegmentLive?
  public var segmentResult: SegmentResult?
  public var nextSegment: SegmentAhead?
  /// Laps so far, counting the one under way.
  public var laps: Int?
  /// Riding a workout that can be dropped back to free riding; or, riding free, today's planned ride to start from here.
  public var inWorkout: Bool?
  public var todaysWorkout: String?
  /// What the finished ride earned: XP, a level-up and its unlocks, badges.
  public var progress: ProgressMoment?

  public struct SegmentLive: Codable, Hashable, Sendable {
    public var name: String
    public var kind: Segment.Kind
    public var elapsedSec: Double
    public var metresToGo: Double
    /// Seconds ahead (negative) or behind your record at this point of the pass.
    public var deltaToRecord: Double?

    public init(name: String, kind: Segment.Kind, elapsedSec: Double, metresToGo: Double, deltaToRecord: Double? = nil) {
      self.name = name
      self.kind = kind
      self.elapsedSec = elapsedSec
      self.metresToGo = metresToGo
      self.deltaToRecord = deltaToRecord
    }
  }

  public struct SegmentResult: Codable, Hashable, Sendable {
    public var name: String
    public var kind: Segment.Kind
    public var seconds: Double
    /// Your best before this effort, when there was one.
    public var previousBest: Double?
    public var rank: Int
    public var fieldSize: Int

    public init(name: String, kind: Segment.Kind, seconds: Double, previousBest: Double?, rank: Int, fieldSize: Int) {
      self.name = name
      self.kind = kind
      self.seconds = seconds
      self.previousBest = previousBest
      self.rank = rank
      self.fieldSize = fieldSize
    }

    public var isRecord: Bool { previousBest.map { seconds < $0 } ?? true }
  }

  public struct SegmentAhead: Codable, Hashable, Sendable {
    public var name: String
    public var kind: Segment.Kind
    public var metres: Double

    public init(name: String, kind: Segment.Kind, metres: Double) {
      self.name = name
      self.kind = kind
      self.metres = metres
    }
  }

  public struct Interval: Codable, Hashable, Sendable {
    public var label: String
    public var targetWatts: Int?
    public var secondsLeft: Int
    public var next: String?
    /// The target's power zone (1–7), the interval's average so far as a share of the target, and why the trainer
    /// isn't holding the target when it isn't.
    public var zone: Int?
    public var averagePercent: Int?
    public var note: String?

    public init(label: String, targetWatts: Int?, secondsLeft: Int, next: String?, zone: Int? = nil,
                averagePercent: Int? = nil, note: String? = nil) {
      self.label = label
      self.targetWatts = targetWatts
      self.secondsLeft = secondsLeft
      self.next = next
      self.zone = zone
      self.averagePercent = averagePercent
      self.note = note
    }
  }

  public struct Junction: Codable, Hashable, Sendable {
    public var name: String
    public var metres: Double
    public var turn: Turn

    public init(name: String, metres: Double, turn: Turn) {
      self.name = name
      self.metres = metres
      self.turn = turn
    }
  }

  public init(title: String, phase: Phase, power: Int? = nil, heartRate: Int? = nil, cadence: Int? = nil, speed: Double = 0,
              distance: Double = 0, elapsedSec: Int = 0, grade: Double = 0, interval: Interval? = nil,
              junction: Junction? = nil, isErg: Bool = false, riders: [GroupStanding]? = nil, draft: Double? = nil,
              partner: PacePartnerStatus? = nil) {
    self.title = title
    self.phase = phase
    self.power = power
    self.heartRate = heartRate
    self.cadence = cadence
    self.speed = speed
    self.distance = distance
    self.elapsedSec = elapsedSec
    self.grade = grade
    self.interval = interval
    self.junction = junction
    self.isErg = isErg
    self.riders = riders
    self.draft = draft
    self.partner = partner
  }
}

/// What a phone asks the Mac's ride to do.
nonisolated public enum RideRemoteCommand: Codable, Hashable, Sendable {
  case start, togglePause, harder, easier, skipInterval, toggleErg, finish
  case turn(Turn)
  /// A new lap, an interval held a minute longer, today's planned ride started from here, or back to free riding.
  case lap, extendInterval, startTodaysWorkout, freeRide
}

/// Everything that crosses the local network between the Mac and a phone.
nonisolated public enum RideRemoteMessage: Codable, Hashable, Sendable {
  case status(RideRemoteStatus)
  /// The Mac has no ride open.
  case idle
  case command(RideRemoteCommand)
}

/// Messages on a stream: each is its JSON preceded by its length as four big-endian bytes.
nonisolated public enum RideRemoteCodec {
  /// The Bonjour service the Mac advertises and phones browse for.
  public static let serviceType = "_zephyr-ride._tcp"
  /// Anything larger is a broken stream, not a message.
  public static let maxMessageBytes = 64 * 1024

  public static func frame(_ message: RideRemoteMessage) throws -> Data {
    let body = try JSONEncoder().encode(message)
    var length = UInt32(body.count).bigEndian
    return Data(bytes: &length, count: 4) + body
  }

  /// Collects bytes as they arrive and hands back whole messages.
  public struct Deframer: Sendable {
    private var buffer = Data()

    public init() {}

    /// Adds `data` and returns the messages it completed. Throws when the stream can't be a run of messages.
    public mutating func push(_ data: Data) throws -> [RideRemoteMessage] {
      buffer.append(data)
      var out: [RideRemoteMessage] = []
      while buffer.count >= 4 {
        let length = buffer.prefix(4).reduce(0) { $0 << 8 | Int($1) }
        guard length <= RideRemoteCodec.maxMessageBytes else { throw DecodingError.dataCorrupted(.init(codingPath: [],
                                                                                                         debugDescription: "Message too large")) }
        guard buffer.count >= 4 + length else { break }
        let body = buffer.subdata(in: buffer.startIndex + 4..<buffer.startIndex + 4 + length)
        buffer = Data(buffer.dropFirst(4 + length))
        out.append(try JSONDecoder().decode(RideRemoteMessage.self, from: body))
      }
      return out
    }
  }
}
