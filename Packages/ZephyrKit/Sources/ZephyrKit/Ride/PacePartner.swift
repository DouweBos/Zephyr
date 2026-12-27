import Foundation

/// A rider who holds one W/kg on any route, flat or climb, for anyone to ride with: picked from the rider's own zones
/// (recovery, endurance, tempo, sweet spot) or set to a steady session's target.
nonisolated public struct PacePartner: Hashable, Sendable, Identifiable, Codable {
  public enum Pace: String, CaseIterable, Hashable, Sendable, Codable {
    case recovery, endurance, tempo, sweetSpot

    public var title: String {
      switch self {
      case .recovery: "Recovery"
      case .endurance: "Endurance"
      case .tempo: "Tempo"
      case .sweetSpot: "Sweet spot"
      }
    }

    /// Share of FTP held: inside each Coggan zone, clear of its edges (sweet spot is 88–94% of FTP).
    public var share: Double {
      switch self {
      case .recovery: 0.50
      case .endurance: 0.68
      case .tempo: 0.83
      case .sweetSpot: 0.90
      }
    }

    var name: String {
      switch self {
      case .recovery: "Wren Calloway"
      case .endurance: "Ansel Hart"
      case .tempo: "Marit Dahl"
      case .sweetSpot: "Oren Vale"
      }
    }
  }

  public let name: String
  public let wattsPerKg: Double
  public let pace: Pace
  /// Set from a session's steady target rather than picked from the zones.
  public let isWorkoutTarget: Bool

  public var id: String { "\(pace.rawValue)-\(wattsPerKg)" }

  public init(name: String, wattsPerKg: Double, pace: Pace, isWorkoutTarget: Bool = false) {
    self.name = name
    self.wattsPerKg = wattsPerKg
    self.pace = pace
    self.isWorkoutTarget = isWorkoutTarget
  }

  /// One partner for each pace, at the rider's own FTP and weight, to a tenth of a W/kg as their tag shows it.
  public static func partners(ftp: Double, kg: Double) -> [PacePartner] {
    Pace.allCases.map { PacePartner(name: $0.name, wattsPerKg: rounded(ftp * $0.share / kg), pace: $0) }
  }

  /// A partner at a steady session's target: recovery and endurance rides whose work holds one power (within 10% of
  /// FTP, no all-out steps), ridden with the partner instead of in ERG.
  @MainActor public static func forWorkout(_ template: WorkoutTemplate, ftp: Double, kg: Double) -> PacePartner? {
    guard template.category == .recovery || template.category == .endurance else { return nil }
    let steps = template.steps(for: .indoor)
    let work = steps.filter { !$0.isRamp }
    guard !work.isEmpty, !steps.contains(where: { $0.allOut }) else { return nil }
    let targets = work.map { $0.target }
    guard let low = targets.min(), let high = targets.max(), high - low <= Self.steadyBand else { return nil }
    let seconds = work.reduce(0) { $0 + Double($1.durationSec) }
    let share = work.reduce(0) { $0 + $1.target * Double($1.durationSec) } / max(1, seconds)
    let pace: Pace = template.category == .recovery ? .recovery : .endurance
    return PacePartner(name: pace.name, wattsPerKg: rounded(ftp * share / kg), pace: pace, isWorkoutTarget: true)
  }

  /// How far apart a steady session's work steps may sit and still be one pace.
  public static let steadyBand = 0.10
  /// Partners all weigh this, so their watts read as their W/kg.
  static let kg = 72.0

  static func rounded(_ wattsPerKg: Double) -> Double { (wattsPerKg * 10).rounded() / 10 }

  /// Power for a stretch of road: the set W/kg on the flat and up climbs (a touch more on the steep, to 8% extra), easing
  /// down descents and coasting from −12.5%, as a steady rider does.
  public static func shape(grade: Double) -> Double {
    grade >= 0 ? 1 + min(0.08, grade * 1.5) : max(0, 1 + grade * 8)
  }
}

/// Where the pace partner is for the HUD: with you in their group, or how far up the road or behind.
nonisolated public struct PacePartnerStatus: Hashable, Sendable, Codable {
  public let name: String
  public let wattsPerKg: Double
  public let gapSeconds: Double
  /// Easing up to bring you back after you were dropped.
  public let isWaiting: Bool
  public let pace: PacePartner.Pace?

  public init(name: String, wattsPerKg: Double, gapSeconds: Double, isWaiting: Bool = false, pace: PacePartner.Pace? = nil) {
    self.name = name
    self.wattsPerKg = wattsPerKg
    self.gapSeconds = gapSeconds
    self.isWaiting = isWaiting
    self.pace = pace
  }

  private enum CodingKeys: String, CodingKey { case name, wattsPerKg, gapSeconds, isWaiting, pace }

  public init(from decoder: Decoder) throws {
    let c = try decoder.container(keyedBy: CodingKeys.self)
    name = try c.decode(String.self, forKey: .name)
    wattsPerKg = try c.decode(Double.self, forKey: .wattsPerKg)
    gapSeconds = try c.decode(Double.self, forKey: .gapSeconds)
    isWaiting = try c.decodeIfPresent(Bool.self, forKey: .isWaiting) ?? false
    pace = try c.decodeIfPresent(PacePartner.Pace.self, forKey: .pace)
  }

  /// Within a couple of seconds of the partner: riding in their group.
  public var isWith: Bool { abs(gapSeconds) <= 2.5 }
}
