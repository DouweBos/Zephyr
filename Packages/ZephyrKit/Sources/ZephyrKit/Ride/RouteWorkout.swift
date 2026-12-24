import Foundation

/// A workout laid along a route: where each interval will fall, picked so the hard ones land on climbs.
nonisolated public struct RouteWorkout: Hashable, Sendable {
  public struct Placement: Hashable, Sendable {
    public let startM: Double
    public let endM: Double
    public let target: Double
    public let isHard: Bool
  }

  public let route: Route
  public let startM: Double
  public let placements: [Placement]
  /// Share of the hard-interval seconds ridden on climbs.
  public let hardOnClimbs: Double

  /// Climbs average this grade or more.
  public static let climbGrade = 0.03
  /// Steps at sweet spot or harder count as hard.
  public static let hardTarget = 0.88
  /// Starting points tried along each route.
  static let startStepM = 250.0

  /// Rides the workout along the route from `startM` at each step's target power and records where steps fall.
  public init(steps: [WorkoutStep], ftp: Double, physics: RidePhysics, route: Route, startM: Double) {
    self.route = route
    self.startM = startM
    var distance = startM, speed = physics.steadySpeed(power: ftp * 0.6, grade: 0)
    var hard = 0.0, hardOnClimb = 0.0
    var placements: [Placement] = []
    for step in steps {
      let begin = distance
      let isHard = step.allOut || step.target >= Self.hardTarget
      // Five-second steps: fine enough for placement, cheap enough to try every start on every route.
      var t = 0
      while t < step.durationSec {
        let dt = min(5, step.durationSec - t)
        let fraction = Double(t) / Double(max(1, step.durationSec))
        let target = step.allOut ? 1.5 : step.powerLow + (step.powerHigh - step.powerLow) * fraction
        speed = physics.advance(speed: speed, power: target * ftp, grade: route.smoothedGrade(at: distance), dt: Double(dt))
        if isHard {
          hard += Double(dt)
          if route.climb(near: distance, within: 0) != nil { hardOnClimb += Double(dt) }
        }
        distance += speed * Double(dt)
        t += dt
      }
      placements.append(Placement(startM: begin, endM: distance, target: step.target, isHard: isHard))
    }
    self.placements = placements
    hardOnClimbs = hard > 0 ? hardOnClimb / hard : 0
  }

  /// The route and start that put the most hard time on climbs; ties go to one that fits in a lap.
  public static func best(for template: WorkoutTemplate, ftp: Double, physics: RidePhysics,
                          routes: [Route] = RouteLibrary.all) -> RouteWorkout? {
    let steps = template.steps(for: .indoor)
    var best: RouteWorkout?
    for route in routes {
      for start in stride(from: 0, to: route.lengthM, by: startStepM) {
        let candidate = RouteWorkout(steps: steps, ftp: ftp, physics: physics, route: route, startM: start)
        guard let current = best else { best = candidate; continue }
        if candidate.hardOnClimbs > current.hardOnClimbs + 0.01
          || (abs(candidate.hardOnClimbs - current.hardOnClimbs) <= 0.01 && candidate.fitsOneLap && !current.fitsOneLap) {
          best = candidate
        }
      }
    }
    return best
  }

  public var distanceM: Double { (placements.last?.endM ?? startM) - startM }
  public var fitsOneLap: Bool { distanceM <= route.lengthM }
}
