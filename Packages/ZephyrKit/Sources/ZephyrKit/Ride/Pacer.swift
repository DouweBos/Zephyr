import Foundation

/// One of the six pacers on Aeolia's fixed W/kg ladder as the ride engine lists them (`ride_engine_pacers`): who, how
/// hard, the route they ride all day, their pace in the rider's zones and the rider index the world draws them as.
nonisolated public struct Pacer: Hashable, Sendable, Identifiable, Codable {
  public let id: Int
  public let name: String
  /// Two-letter country code, shown as text.
  public let country: String
  public let wattsPerKg: Double
  public let routeID: String
  /// Their kit up the ladder, 0 to 5 (`RiderLook.pacer(_:)`).
  public let look: Int
  /// Their pace in the rider's Coggan zones ("Endurance").
  public let zone: String
  /// The pacer nearest a steady session's target.
  public let suggested: Bool
  /// The rider index the world draws them as.
  public let slot: Int

  public init(id: Int, name: String, country: String, wattsPerKg: Double, routeID: String, look: Int, zone: String,
              suggested: Bool = false, slot: Int = 0) {
    self.id = id
    self.name = name
    self.country = country
    self.wattsPerKg = wattsPerKg
    self.routeID = routeID
    self.look = look
    self.zone = zone
    self.suggested = suggested
    self.slot = slot
  }

  /// A steady recovery or endurance session's target W/kg, to a tenth: its work's duration-weighted target when no step
  /// is all out and the work sits within 10% of FTP of one target; nil for interval sessions (sim's `steady_target`).
  @MainActor public static func steadyTarget(_ template: WorkoutTemplate, ftp: Double, kg: Double) -> Double? {
    guard template.category == .recovery || template.category == .endurance else { return nil }
    let steps = template.steps(for: .indoor)
    let work = steps.filter { !$0.isRamp }
    guard !work.isEmpty, !steps.contains(where: { $0.allOut }) else { return nil }
    let targets = work.map { $0.target }
    guard let low = targets.min(), let high = targets.max(), high - low <= steadyBand else { return nil }
    let seconds = work.reduce(0) { $0 + Double($1.durationSec) }
    let share = work.reduce(0) { $0 + $1.target * Double($1.durationSec) } / max(1, seconds)
    return (ftp * share / kg * 10).rounded() / 10
  }

  /// How far apart a steady session's work steps may sit and still be one pace.
  public static let steadyBand = 0.10
  /// Pacers and event leaders all weigh this, so their watts read as their W/kg.
  public static let kg = 72.0
}

/// The pacer's group you're in, or the nearest pacer on your road, for the group card; an event's group ride leader
/// shows the same way.
nonisolated public struct PacerGroupStatus: Hashable, Sendable, Codable {
  public let pacerId: Int
  public let name: String
  public let country: String?
  public let wattsPerKg: Double
  /// The pacer and everyone following them; 0 when not counted (an event's leader).
  public let riders: Int
  public let gapSeconds: Double
  public let isIn: Bool

  public init(pacerId: Int, name: String, country: String? = nil, wattsPerKg: Double, riders: Int = 0, gapSeconds: Double,
              isIn: Bool) {
    self.pacerId = pacerId
    self.name = name
    self.country = country
    self.wattsPerKg = wattsPerKg
    self.riders = riders
    self.gapSeconds = gapSeconds
    self.isIn = isIn
  }
}

/// The time ridden in one pacer's group, for the summary ("Rode with Ansel Hart's group for 23 min").
nonisolated public struct PacerGroupTime: Hashable, Sendable, Codable {
  public let pacer: String
  public let seconds: Double

  public init(pacer: String, seconds: Double) {
    self.pacer = pacer
    self.seconds = seconds
  }

  public var line: String { "Rode with \(pacer)'s group for \(max(1, Int((seconds / 60).rounded()))) min" }
}

extension RiderLook {
  /// Jersey, accent, frame and fade pairings that look good together, for the world's riders.
  static let worldPairings: [(Paint, Paint, Paint, Paint)] = [
    (.navy, .orange, .white, .orange), (.red, .white, .black, .red), (.yellow, .black, .black, .yellow),
    (.green, .white, .white, .green), (.sky, .navy, .navy, .sky), (.salmon, .navy, .white, .salmon),
    (.lilac, .black, .black, .lilac), (.black, .red, .red, .black), (.white, .red, .white, .red),
    (.orange, .navy, .black, .orange), (.mint, .navy, .white, .mint), (.sand, .green, .green, .sand),
    (.navy, .yellow, .navy, .yellow), (.black, .mint, .black, .mint), (.white, .sky, .sky, .navy)
  ]
  /// The yoke on a white bike is the pacers' signature, so the world's riders wear every other design.
  static let worldDesigns: [KitDesign] = [.sidePanels, .sash, .chestHoop, .halftone, .chevron]

  /// World rider kit `k` (the lobby's `kit`, one per drawn slot): each its own pairing and design, bike colour, helmet,
  /// build, skin and hair, so a group reads as many different people.
  public static func worldKit(_ k: Int) -> RiderLook {
    let p = worldPairings[k % worldPairings.count]
    let design = worldDesigns[(k / worldPairings.count + k) % worldDesigns.count]
    let build = Build.allCases[(k * 3 + 1) % Build.allCases.count]
    var look = RiderLook(build: build, skin: Skin.allCases[(k * 2 + 1) % Skin.allCases.count],
                     hair: Hair.allCases[(k * 5) % Hair.allCases.count], jersey: p.0, accent: p.1, design: design,
                     sponsor: Sponsor.allCases[(k / 2) % Sponsor.allCases.count], helmet: k % 3 == 0 ? p.0 : p.1,
                     lens: Lens.allCases[(k * 7) % Lens.allCases.count], frame: p.2, fade: p.3,
                     rims: Rims.allCases[k % Rims.allCases.count], tanWalls: k % 4 == 1, socks: k % 2 == 0 ? .white : p.1,
                     shoes: k % 3 == 2 ? .black : .white)
    // A style of their sex's own, so a group isn't four haircuts by build.
    look.hairStyle = build == .woman ? [.ponytail, .bob][(k / 4) % 2] : [.crewCut, .swept, .tousled][(k / 4 + k) % 3]
    return look
  }
}
