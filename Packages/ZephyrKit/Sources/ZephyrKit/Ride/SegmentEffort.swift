import Foundation

/// A group rider's time on a segment, ridden in the same ride.
nonisolated public struct FieldTime: Codable, Hashable, Sendable {
  public let name: String
  public let seconds: Double

  public init(name: String, seconds: Double) {
    self.name = name
    self.seconds = seconds
  }
}

/// One ride of a segment, saved on the activity.
nonisolated public struct SegmentEffort: Codable, Hashable, Sendable, Identifiable {
  public let segmentID: String
  public let name: String
  public let kind: Segment.Kind
  public let lengthM: Double
  public let seconds: Double
  /// Seconds into the ride it began.
  public let startSec: Double
  public let avgPower: Double?
  /// ERG held a workout's target for some of it: timed, but the trainer never felt the road.
  public let erg: Bool
  /// Seconds elapsed at each tenth of the way, 0 first and `seconds` last, for a ghost to race.
  public let splits: [Double]
  /// The group's riders who finished the same pass, fastest first.
  public internal(set) var field: [FieldTime]

  public var id: String { "\(segmentID)@\(Int(startSec))" }

  public init(segmentID: String, name: String, kind: Segment.Kind, lengthM: Double, seconds: Double, startSec: Double,
              avgPower: Double?, erg: Bool, splits: [Double], field: [FieldTime] = []) {
    self.segmentID = segmentID
    self.name = name
    self.kind = kind
    self.lengthM = lengthM
    self.seconds = seconds
    self.startSec = startSec
    self.avgPower = avgPower
    self.erg = erg
    self.splits = splits
    self.field = field
  }

  /// Your place among the field who rode it with you, 1 first.
  public var rank: Int { field.filter { $0.seconds < seconds }.count + 1 }
  public var fieldSize: Int { field.count + 1 }
  public var speedKmh: Double { seconds > 0 ? lengthM / seconds * 3.6 : 0 }

  /// Ahead (negative) or behind a ghost who rode these splits, at `fraction` of the way with `elapsed` seconds gone.
  public static func ghostDelta(elapsed: Double, fraction: Double, splits: [Double]) -> Double? {
    guard splits.count >= 2 else { return nil }
    let f = min(1, max(0, fraction)) * Double(splits.count - 1)
    let i = min(splits.count - 2, Int(f))
    return elapsed - (splits[i] + (splits[i + 1] - splits[i]) * (f - Double(i)))
  }
}

/// Your best on a segment, and from which ride.
nonisolated public struct SegmentRecord: Hashable, Sendable {
  public let effort: SegmentEffort
  public let date: Date
  public let activityID: String
  public let activityName: String
}

/// Your segment history from your saved rides: personal records and how many times you've ridden each.
nonisolated public struct SegmentHistory: Hashable, Sendable {
  private var efforts: [String: [SegmentRecord]] = [:]

  public init(activities: [Activity]) {
    for activity in activities {
      for effort in activity.segmentEfforts ?? [] {
        efforts[effort.segmentID, default: []].append(SegmentRecord(
          effort: effort, date: activity.startDate.addingTimeInterval(effort.startSec), activityID: activity.id,
          activityName: activity.name))
      }
    }
    for key in efforts.keys { efforts[key]?.sort { $0.effort.seconds < $1.effort.seconds } }
  }

  /// Fastest first.
  public func efforts(on segmentID: String) -> [SegmentRecord] { efforts[segmentID] ?? [] }
  public func personalRecord(on segmentID: String) -> SegmentRecord? { efforts[segmentID]?.first }

  /// Where a time would place among your own efforts, 1 best.
  public func rank(of seconds: Double, on segmentID: String) -> Int {
    efforts(on: segmentID).filter { $0.effort.seconds < seconds }.count + 1
  }
}
