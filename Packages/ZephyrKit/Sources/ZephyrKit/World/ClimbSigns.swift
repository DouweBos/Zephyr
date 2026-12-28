import Foundation

/// A kilometre of a climb as its distance board reads it, in the style of the French cols' roadside stones: the
/// kilometres left to the top and the average gradient of the kilometre ahead.
nonisolated public struct ClimbKilometre: Hashable, Sendable {
  /// Where its board stands and where the kilometre ends, in the metres it was measured in.
  public let startM: Double
  public let endM: Double
  public let kmToGo: Int
  /// Rise over run of the kilometre ahead.
  public let grade: Double

  /// Climbs shorter than this have no distance boards.
  public static let minimumClimbM = 2000.0

  /// A board every whole kilometre back from `topM`, each reading the kilometre ahead; the stretch below the first
  /// board has none. `elevation` reads heights in the same metres as `footM` and `topM`.
  public static func boards(footM: Double, topM: Double, elevation: (Double) -> Double) -> [ClimbKilometre] {
    guard topM - footM >= minimumClimbM else { return [] }
    let count = Int((topM - footM) / 1000)
    return (1...count).reversed().map { k in
      let start = topM - Double(k) * 1000, end = start + 1000
      return ClimbKilometre(startM: start, endM: end, kmToGo: k, grade: (elevation(end) - elevation(start)) / 1000)
    }
  }
}

extension Segment {
  /// A climb's distance boards, in metres ridden from the segment's start.
  public func kilometres(on road: Road) -> [ClimbKilometre] {
    guard kind == .climb else { return [] }
    return ClimbKilometre.boards(footM: 0, topM: lengthM) { road.elevation(at: forward ? startM + $0 : startM - $0) }
  }
}

extension Route {
  /// The kilometre of a climb the rider is on, as the boards beside the road read it; nil off a climb segment or
  /// below its first board.
  public func climbKilometre(at distanceM: Double) -> ClimbKilometre? {
    let d = wrap(distanceM)
    guard let climb = segments.first(where: { $0.segment.kind == .climb && d >= $0.startM && d < $0.endM }) else { return nil }
    return ClimbKilometre.boards(footM: climb.startM, topM: climb.endM, elevation: elevation(at:)).last { $0.startM <= d }
  }
}

extension ClimbIsland {
  /// How many hairpins a climb's signs number, where that's fixed: the Alpe's 21, counted down to 1 near the top.
  static let signedHairpins = ["alpe-dhuez": 21]

  /// The climb road's hairpins from the foot with the number on each one's sign, counting down to 1 at the last.
  public func numberedHairpins(on road: Road) -> [(hairpin: Hairpin, number: Int)] {
    let bends = road.hairpins
    let count = min(bends.count, Self.signedHairpins[id] ?? bends.count)
    return bends.prefix(count).enumerated().map { ($1, count - $0) }
  }
}

/// The wind that strengthens up the Ventoux's bare top, the Giant of Provence's mistral: seen in the plants and clouds
/// and heard, never felt, as weather's wind never reaches the trainer.
nonisolated public enum SummitWind {
  /// Extra wind at a point, m/s: none below Chalet Reynard (1400 m), rising to `summitMS` at the Ventoux's top.
  public static func extra(x: Double, y: Double, elevationM: Double, map: WorldMap = .aeolia) -> Double {
    guard let island = map.island(x: x, y: y), island.id == "ventoux-bedoin" else { return 0 }
    return summitMS * smoothstep(1400, 1900, elevationM - island.elevationShift)
  }

  public static let summitMS = 11.0
}
