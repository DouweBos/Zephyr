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
  /// The pacer's group you're in ("In <name>'s group"), or the nearest pacer and how far off they are.
  public var pacerGroup: PacerGroupStatus?
  /// How many ride on Aeolia right now, you included ("72 riding on Aeolia").
  public var ridingOnAeolia: Int?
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
  /// This ride, so the phone comes up once for it; and the setup it goes with.
  public var rideID: String?
  public var setupKey: String?
  /// Where you are along the route and the riders on the road round you, in the setup's metres.
  public var position: Double?
  public var pack: [Double]?
  /// Your race rivals among them.
  public var rivals: [Double]?
  /// Seconds into the workout, for its chart's playhead.
  public var workoutSec: Int?
  /// Once finished: what was saved, or that it was too short to keep.
  public var summary: Summary?
  /// Riding an event: the pen's countdown, your race position, the newest line's points and your result. Optional, so a
  /// phone from before events still reads the status, and one talking to an older Mac just has no race card.
  public var event: EventStatus?

  public struct EventStatus: Codable, Hashable, Sendable {
    public var name: String
    public var kind: RideEvent.Kind
    /// Metres from the gun to the line.
    public var distanceM: Double
    public var penSeconds: Double?
    public var position: RacePosition?
    /// A sprint or KOM line while the Mac's banner shows it.
    public var line: LineResult?
    /// Over your line: your place and the results so far, while the Mac's finish card shows.
    public var finish: EventResult?
    /// A group ride's fence while you're past it, that you just left the event, and the sticky bottle while you're
    /// dropped; a race's field offered as rivals. Optional, so a phone from before them reads past.
    public var fence: FenceStatus?
    public var leftEvent: Bool?
    public var catchUp: CatchUpStatus?
    public var rivalPicks: RivalPicks?
    /// Watching the rest of a race after your line: who the Mac's camera follows and the results so far.
    public var watching: RaceWatchStatus?

    public init(name: String, kind: RideEvent.Kind, distanceM: Double, penSeconds: Double? = nil, position: RacePosition? = nil,
                line: LineResult? = nil, finish: EventResult? = nil) {
      self.name = name
      self.kind = kind
      self.distanceM = distanceM
      self.penSeconds = penSeconds
      self.position = position
      self.line = line
      self.finish = finish
    }
  }

  /// The virtual gear (1–24) while it sets the trainer, and the trainer difficulty in percent; older Macs send neither.
  public var gear: Int?
  public var trainerDifficulty: Int?
  /// The camera Zephyr World shows the ride through; nil from an older Mac or over the flat ride view.
  public var camera: RideCamera?
  /// The smart fan's mode and percent while one is connected; nil without a fan or from an older Mac.
  public var fanMode: FanMode?
  public var fanPercent: Int?
  /// The rider riding on a Mac shared by several: their account id, so a phone signed in as someone else only watches,
  /// and their name for the companion. Optional, so either side reads past an older one.
  public var riderID: String?
  public var riderName: String?
  /// Set for each phone: another phone connected first and drives the ride, so this one only watches. Nil from an
  /// older Mac.
  public var viewOnly: Bool?
  /// The device riding and hosting: a Mac, or an iPad or iPhone riding itself. Nil from an older Mac.
  public var host: HostDevice?

  public enum HostDevice: String, Codable, Hashable, Sendable {
    case mac, iPad, iPhone

    public var name: String {
      switch self {
      case .mac: "Mac"
      case .iPad: "iPad"
      case .iPhone: "iPhone"
      }
    }
  }

  /// What the companion calls the device riding: "the Mac" unless an iPad or iPhone says it's riding.
  public var hostName: String { (host ?? .mac).name }

  public struct Summary: Codable, Hashable, Sendable {
    public var isSaved: Bool
    public var durationSec: Int
    public var distanceM: Double
    public var climbedM: Double
    public var tss: Double?
    public var normalizedPower: Double?
    /// What the plan made of it: today's session done, or cut short.
    public var planLine: String?
    /// The event's result saved with it.
    public var eventResult: EventResult?
    /// Small JPEGs of the ride's gallery, in the order taken; nil from an older Mac.
    public var gallery: [Still]?
    /// The ride waits for Save on the Mac (its save step), under this title.
    public var awaitsSave: Bool?
    public var title: String?
    /// The server's report in a line each: "230 of 300 TSS this week · 3 weeks on plan", "Fresh → Productive".
    public var weekLine: String?
    public var formLine: String?

    public init(isSaved: Bool, durationSec: Int = 0, distanceM: Double = 0, climbedM: Double = 0, tss: Double? = nil,
                normalizedPower: Double? = nil, planLine: String? = nil, eventResult: EventResult? = nil) {
      self.isSaved = isSaved
      self.durationSec = durationSec
      self.distanceM = distanceM
      self.climbedM = climbedM
      self.tss = tss
      self.normalizedPower = normalizedPower
      self.planLine = planLine
      self.eventResult = eventResult
    }
  }

  /// One still of the ride's gallery as the phone shows it: what it was and a thumbnail a few kilobytes big.
  public struct Still: Codable, Hashable, Sendable {
    public var kind: RideMoment.Kind
    public var caption: String
    public var jpeg: Data

    public init(kind: RideMoment.Kind, caption: String, jpeg: Data) {
      self.kind = kind
      self.caption = caption
      self.jpeg = jpeg
    }

    /// The thumbnails cross twice a second inside the status, which must stay under the stream's limit: as many as fit
    /// in `budget` bytes, in order.
    public static let budget = 36 * 1024

    public static func fitting(_ stills: [Still], budget: Int = Still.budget) -> [Still] {
      var left = budget
      return stills.prefix { still in
        left -= still.jpeg.count
        return left >= 0
      }.map { $0 }
    }
  }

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
    /// Its place in the workout, so the phone can tell a new interval from a longer or nudged one.
    public var index: Int?
    /// A rep ridden by feel at maximal sustainable effort: the watts are only a guide, the trainer released.
    public var guideWatts: Int?

    public init(label: String, targetWatts: Int?, secondsLeft: Int, next: String?, zone: Int? = nil,
                averagePercent: Int? = nil, note: String? = nil, index: Int? = nil, guideWatts: Int? = nil) {
      self.label = label
      self.targetWatts = targetWatts
      self.guideWatts = guideWatts
      self.secondsLeft = secondsLeft
      self.next = next
      self.zone = zone
      self.averagePercent = averagePercent
      self.note = note
      self.index = index
    }

    public var targetText: String { RideRemoteStatus.targetText(watts: targetWatts, guide: guideWatts) }
  }

  /// The target as the Mac's workout card says it: watts, "By feel" for a max-sustainable rep, else "All out".
  public static func targetText(watts: Int?, guide: Int?) -> String {
    if let watts { return "\(watts) W" }
    return guide != nil ? "By feel" : "All out"
  }

  public static func guideText(_ guide: Int?) -> String? {
    guide.map { "About \($0) W as a guide" }
  }

  public struct Junction: Codable, Hashable, Sendable {
    public var name: String
    public var metres: Double
    public var turn: Turn
    /// Its turn cards, one for each way on; nil from an older Mac.
    public var cards: TurnChoice?

    public init(name: String, metres: Double, turn: Turn, cards: TurnChoice? = nil) {
      self.name = name
      self.metres = metres
      self.turn = turn
      self.cards = cards
    }
  }

  public init(title: String, phase: Phase, power: Int? = nil, heartRate: Int? = nil, cadence: Int? = nil, speed: Double = 0,
              distance: Double = 0, elapsedSec: Int = 0, grade: Double = 0, interval: Interval? = nil,
              junction: Junction? = nil, isErg: Bool = false, riders: [GroupStanding]? = nil, draft: Double? = nil,
              pacerGroup: PacerGroupStatus? = nil, ridingOnAeolia: Int? = nil) {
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
    self.pacerGroup = pacerGroup
    self.ridingOnAeolia = ridingOnAeolia
  }
}

/// What a phone asks the Mac's ride to do.
nonisolated public enum RideRemoteCommand: Codable, Hashable, Sendable {
  case start, togglePause, harder, easier, skipInterval, toggleErg, finish
  case turn(Turn)
  /// A new lap, an interval held a minute longer, today's planned ride started from here, or back to free riding.
  case lap, extendInterval, startTodaysWorkout, freeRide
  /// A library workout started from here, by its template id.
  case startWorkout(String)
  /// One virtual gear harder or easier, and the trainer difficulty in percent; an older Mac skips them.
  case shift(up: Bool)
  case trainerDifficulty(Int)
  /// A group ride's sticky bottle, and a race rival picked or let go by id; an older Mac skips them.
  case stickyBottle
  case rival(Int)
  /// The next camera, or a chosen one, in Zephyr World; an older Mac skips them.
  case cycleCamera
  case camera(RideCamera)
  /// A still of the ride for its gallery, from the camera showing.
  case snapPhoto
  /// What the smart fan follows; an older Mac skips it.
  case fanMode(FanMode)
}

/// The first message each way: which protocol the sender speaks, and from a phone the account it's signed in to.
nonisolated public struct RideRemoteHello: Codable, Hashable, Sendable {
  public var version: Int
  /// The phone's account id; nil from a Mac, a phone signed out, or one from before several riders shared a Mac.
  public var accountID: String?
  /// The companion's Live Activity push token, so the Mac can keep the lock screen current through the Worker while
  /// the link is down; said again in a later hello once iOS issues it.
  public var activityToken: String?

  public init(version: Int = RideRemoteCodec.version, accountID: String? = nil, activityToken: String? = nil) {
    self.version = version
    self.accountID = accountID
    self.activityToken = activityToken
  }
}

/// Who may drive a ride from a phone: a phone signed in to the riding rider's account, or one that says no account
/// (signed out, or from before accounts crossed the link). A phone signed in as another rider only watches.
nonisolated public enum RideRemoteAccess {
  public static func allowsControl(phone: String?, rider: String?) -> Bool {
    guard let phone, let rider else { return true }
    return phone == rider
  }

  /// Which phone drives the ride: the first connected (lowest `order`) that may control it; every other one watches.
  public static func controller<ID: Hashable>(among phones: [(id: ID, order: Int, account: String?)], rider: String?) -> ID? {
    phones.filter { allowsControl(phone: $0.account, rider: rider) }.min { $0.order < $1.order }?.id
  }
}

/// Everything that crosses the local network between the Mac and a phone.
nonisolated public enum RideRemoteMessage: Codable, Hashable, Sendable {
  case status(RideRemoteStatus)
  /// The Mac has no ride open.
  case idle
  case command(RideRemoteCommand)
  case hello(RideRemoteHello)
  case setup(RideRemoteSetup)
  /// The assistant on the phone through the Mac, whether or not a ride is open; an older peer skips them.
  case assistantRequest(AssistantRemoteRequest)
  case assistantEvent(AssistantRemoteEvent)
}

/// Messages on a stream: each is its JSON preceded by its length as four big-endian bytes.
nonisolated public enum RideRemoteCodec {
  /// The Bonjour service the Mac advertises and phones browse for.
  public static let serviceType = "_zephyr-ride._tcp"
  /// Bumped when a message changes in a way the other side can't read past.
  public static let version = 2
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

    /// Adds `data` and returns the messages it completed, skipping whole ones it can't read (from a newer build).
    /// Throws when the stream can't be a run of messages.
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
        if let message = try? JSONDecoder().decode(RideRemoteMessage.self, from: body) { out.append(message) }
      }
      return out
    }
  }
}
