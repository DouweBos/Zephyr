import Foundation

/// One thing a ride tells the trainer.
public enum TrainerCommand: Hashable, Sendable {
  /// ERG target in watts; nil releases the trainer.
  case targetPower(Int?)
  /// Ride the road: grade (already scaled by trainer difficulty) and the surface's Crr.
  case simulation(grade: Double, crr: Double)
  /// The share of air drag the draft takes off a simulated road.
  case draft(Double)
  /// The surface's vibration, felt without changing the resistance.
  case roadFeel(RoadFeel)
}

/// Decides what the trainer hears, in one place, so a held ERG target never hears the road's gradient, surface or
/// draft; and writes only what changed enough to matter.
public struct TrainerDirector: Hashable, Sendable {
  public enum Control: Hashable, Sendable {
    case erg(Int)
    case road(grade: Double, crr: Double, draft: Double)
    case released
  }

  /// The road under the rider in the world, before trainer difficulty.
  public struct Road: Hashable, Sendable {
    public var grade: Double
    public var crr: Double
    public var draft: Double
    public var difficulty: Double

    public init(grade: Double, crr: Double, draft: Double, difficulty: Double) {
      self.grade = grade
      self.crr = crr
      self.draft = draft
      self.difficulty = difficulty
    }
  }

  /// ERG while the workout holds a target; otherwise the road in the world, or a released trainer indoors and when paused.
  public static func control(player: WorkoutPlayer?, road: Road?, paused: Bool = false) -> Control {
    if paused { return .released }
    if let watts = player?.ergWatts { return .erg(watts) }
    guard let road else { return .released }
    return .road(grade: (trainerGrade(road) * 1000).rounded() / 1000, crr: road.crr, draft: (road.draft * 20).rounded() / 20)
  }

  /// Descents ease by half again and stop at a floor, so indoors, where nothing coasts, the legs keep something to push.
  public static let descentShare = 0.5
  public static let descentFloor = -0.02

  /// The grade the trainer resists with: climbs scaled by difficulty, descents eased further.
  public static func trainerGrade(_ road: Road) -> Double {
    let scaled = road.grade * road.difficulty
    guard scaled < 0 else { return scaled }
    return max(scaled * descentShare, descentFloor)
  }

  /// The grade is resent when it moves this much.
  public static let gradeStep = 0.002

  private var mode: Control?
  private var grade: Double?
  private var crr: Double?
  private var draft: Double?
  private var feel: RoadFeel?

  public init() {}

  /// The commands that take the trainer from what it was last told to `control`, and to `feel` when given.
  public mutating func commands(for control: Control, feel: RoadFeel? = nil) -> [TrainerCommand] {
    var out: [TrainerCommand] = []
    switch control {
    case .erg(let watts):
      if mode != control { out.append(.targetPower(watts)) }
      grade = nil
      crr = nil
      draft = nil
    case .road(let newGrade, let newCrr, let newDraft):
      let entering: Bool = if case .road = mode { false } else { true }
      if entering || draft != newDraft {
        out.append(.draft(newDraft))
        draft = newDraft
      }
      if entering || grade.map({ abs($0 - newGrade) >= Self.gradeStep }) ?? true || crr != newCrr {
        out.append(.simulation(grade: newGrade, crr: newCrr))
        grade = newGrade
        crr = newCrr
      }
    case .released:
      if mode != .released { out.append(.targetPower(nil)) }
      grade = nil
      crr = nil
      draft = nil
    }
    mode = control
    if let feel, feel != self.feel {
      out.append(.roadFeel(feel))
      self.feel = feel
    }
    return out
  }

  /// Forget what was sent, so the next call writes everything again (after a reconnect or a manual change).
  public mutating func forget() {
    self = TrainerDirector()
  }
}
