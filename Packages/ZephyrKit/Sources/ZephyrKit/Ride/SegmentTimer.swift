import Foundation

/// Times everyone in a ride over the route's segments: a pass starts when a rider crosses a segment's start line and
/// ends at its finish line, each crossing timed between ticks. Only whole passes count, so a ride starting part-way
/// along one doesn't time it. You are rider 0; the group's riders fill in the field your efforts are ranked against.
nonisolated public struct SegmentTimer: Hashable, Sendable {
  /// A rider on the move: their id, name, metres along the route (laps included) and power.
  public struct Rider: Sendable {
    public let id: Int
    public let name: String
    public let distance: Double
    public let power: Double

    public init(id: Int, name: String, distance: Double, power: Double) {
      self.id = id
      self.name = name
      self.distance = distance
      self.power = power
    }
  }

  /// Your pass under way.
  public struct Live: Hashable, Sendable {
    public let segment: Segment
    public let elapsed: Double
    public let metresToGo: Double
    public let fraction: Double
    /// The group's riders who've already finished this pass, fastest first.
    public let field: [FieldTime]

    public init(segment: Segment, elapsed: Double, metresToGo: Double, fraction: Double, field: [FieldTime]) {
      self.segment = segment
      self.elapsed = elapsed
      self.metresToGo = metresToGo
      self.fraction = fraction
      self.field = field
    }
  }

  struct Pass: Hashable, Sendable {
    let segment: Segment
    /// Route metres, laps included, of its start and finish lines this time round.
    let startM: Double
    let endM: Double
    let startTime: Double
    var splits: [Double] = [0]
    var work = 0.0
    var erg = false

    var key: String { "\(segment.id)@\(Int(startM))" }
  }

  public private(set) var time = 0.0
  /// Your finished efforts, in order.
  public private(set) var efforts: [SegmentEffort] = []
  private var passes: [Int: [Pass]] = [:]
  private var last: [Int: Double] = [:]
  private var fields: [String: [FieldTime]] = [:]
  private var effortKeys: [String: Int] = [:]

  /// A resumed ride's efforts so far; passes under way when the app closed don't count, as a pass starting part-way doesn't.
  public mutating func restore(efforts: [SegmentEffort]) {
    self.efforts = efforts
  }

  public init() {}

  /// Moves the clock on `dt` seconds with everyone where they are now; returns the efforts you finished in it.
  @discardableResult
  public mutating func step(route: Route, riders: [Rider], dt: Double, erg: Bool = false) -> [SegmentEffort] {
    let before = time
    time += dt
    var finished: [SegmentEffort] = []
    for rider in riders {
      defer { last[rider.id] = rider.distance }
      guard let from = last[rider.id], rider.distance > from else { continue }
      let to = rider.distance
      let at = { (m: Double) in before + (m - from) / (to - from) * dt }
      var open = passes[rider.id] ?? []
      for k in open.indices {
        let tenth = (open[k].endM - open[k].startM) / 10
        while open[k].splits.count < 11, open[k].startM + Double(open[k].splits.count) * tenth <= to {
          open[k].splits.append(at(open[k].startM + Double(open[k].splits.count) * tenth) - open[k].startTime)
        }
        open[k].work += rider.power * dt
        open[k].erg = open[k].erg || (rider.id == 0 && erg)
      }
      for pass in open where pass.endM <= to {
        let seconds = at(pass.endM) - pass.startTime
        if rider.id == 0 {
          finished.append(finish(pass, seconds: seconds))
        } else {
          record(FieldTime(name: rider.name, seconds: seconds), on: pass.key)
        }
      }
      open.removeAll { $0.endM <= to }
      for segment in route.segments {
        for line in starts(of: segment, route: route, between: from, and: to) {
          open.append(Pass(segment: segment.segment, startM: line, endM: line + segment.lengthM, startTime: at(line),
                           erg: rider.id == 0 && erg))
        }
      }
      passes[rider.id] = open
    }
    return finished
  }

  /// Your pass under way, if you're in one.
  public func live(distance: Double) -> Live? {
    guard let pass = passes[0]?.min(by: { $0.endM < $1.endM }) else { return nil }
    let length = pass.endM - pass.startM
    return Live(segment: pass.segment, elapsed: time - pass.startTime, metresToGo: max(0, pass.endM - distance),
                fraction: length > 0 ? min(1, max(0, (distance - pass.startM) / length)) : 0,
                field: fields[pass.key] ?? [])
  }

  /// Start lines crossed going from `from` to `to`, in route metres with laps included.
  private func starts(of segment: RouteSegment, route: Route, between from: Double, and to: Double) -> [Double] {
    guard route.isLoop, route.lengthM > 0 else { return from < segment.startM && segment.startM <= to ? [segment.startM] : [] }
    let lap = route.lengthM
    var k = ((from - segment.startM) / lap).rounded(.down) + 1
    var out: [Double] = []
    while segment.startM + k * lap <= to {
      out.append(segment.startM + k * lap)
      k += 1
    }
    return out
  }

  private mutating func finish(_ pass: Pass, seconds: Double) -> SegmentEffort {
    var splits = pass.splits
    while splits.count < 11 { splits.append(seconds) }
    splits[10] = seconds
    let effort = SegmentEffort(segmentID: pass.segment.id, name: pass.segment.name, kind: pass.segment.kind,
                               lengthM: pass.segment.lengthM, seconds: seconds, startSec: pass.startTime,
                               avgPower: seconds > 0 ? pass.work / seconds : nil, erg: pass.erg, splits: splits,
                               field: fields[pass.key] ?? [])
    effortKeys[pass.key] = efforts.count
    efforts.append(effort)
    return effort
  }

  /// A group rider's time joins the pass's field, and your effort's if you've already finished it.
  private mutating func record(_ time: FieldTime, on key: String) {
    fields[key, default: []].append(time)
    fields[key]?.sort { $0.seconds < $1.seconds }
    if let index = effortKeys[key] { efforts[index].field = fields[key] ?? [] }
  }
}
