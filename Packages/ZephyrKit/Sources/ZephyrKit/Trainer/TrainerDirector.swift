import Foundation

/// One thing a ride tells the trainer.
public enum TrainerCommand: Hashable, Sendable {
  /// ERG target in watts; nil releases the trainer.
  case targetPower(Int?)
  /// Ride the road: grade (already as felt: difficulty, descents, the virtual gear) and the surface's Crr.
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

  /// The road under the rider in the world, and how the trainer should feel it.
  public struct Road: Hashable, Sendable {
    public var grade: Double
    public var crr: Double
    public var draft: Double
    public var feel: TrainerFeel
    /// The virtual gear and the cadence it's turned at, used only with virtual shifting on.
    public var gear: Int
    public var cadence: Double?
    /// Rider and bike, for the force a virtual gear asks.
    public var massKg: Double

    public init(grade: Double, crr: Double, draft: Double, feel: TrainerFeel = .standard, gear: Int = VirtualGears.neutral,
                cadence: Double? = nil, massKg: Double = 80) {
      self.grade = grade
      self.crr = crr
      self.draft = draft
      self.feel = feel
      self.gear = gear
      self.cadence = cadence
      self.massKg = massKg
    }
  }

  /// ERG while the workout holds a target; otherwise the road in the world, or a released trainer indoors and when paused.
  /// A held target never reads the road, so no feel setting or gear can reach it.
  public static func control(player: WorkoutPlayer?, road: Road?, paused: Bool = false) -> Control {
    if paused { return .released }
    if let watts = player?.ergWatts { return .erg(watts) }
    guard var road else { return .released }
    // The trainer hears the draft in 5% steps; a virtual gear reckons with the same.
    road.draft = (road.draft * 20).rounded() / 20
    return .road(grade: (trainerGrade(road) * 1000).rounded() / 1000, crr: road.crr, draft: road.draft)
  }

  /// The grade the trainer resists with: the road as felt (difficulty, descents), then the virtual gear when shifting.
  public static func trainerGrade(_ road: Road) -> Double {
    let felt = road.feel.feltGrade(road.grade)
    guard road.feel.virtualShifting else { return felt }
    return VirtualGears.trainerGrade(felt: felt, gear: road.gear, cadence: road.cadence, crr: road.crr, draft: road.draft,
                                     massKg: road.massKg)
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
