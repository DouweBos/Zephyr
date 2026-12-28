import Foundation

/// A workout laid along a route: where each interval will fall, picked so the hard ones land on climbs.
nonisolated public struct RouteWorkout: Hashable, Sendable {
  public struct Placement: Hashable, Sendable {
    public let startM: Double
    public let endM: Double
    public let target: Double
    public let isHard: Bool

    public init(startM: Double, endM: Double, target: Double, isHard: Bool) {
      self.startM = startM
      self.endM = endM
      self.target = target
      self.isHard = isHard
    }
  }

  public let route: Route
  public let startM: Double
  public let placements: [Placement]
  /// Share of the hard-interval seconds ridden on climbs.
  public let hardOnClimbs: Double
  /// Share of the hard-interval seconds ridden on a climb's steady stretches, where the power can stay put.
  public let hardOnSteady: Double
  /// Share of the easier seconds (warm-up, recoveries, cool-down) ridden on climbs, crawling up them in ERG.
  public let easyOnClimbs: Double
  /// All-out steps, and how many start on a sprint segment.
  public let sprints: Int
  public let sprintsOnSegments: Int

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
    var hard = 0.0, hardOnClimb = 0.0, hardOnSteadyStretch = 0.0, easy = 0.0, easyOnClimb = 0.0
    var placements: [Placement] = []
    var sprints = 0, onSegments = 0
    for step in steps {
      let begin = distance
      if step.allOut {
        sprints += 1
        if route.segment(at: begin)?.segment.kind == .sprint { onSegments += 1 }
      }
      let isHard = step.allOut || step.target >= Self.hardTarget
      // Five-second steps: fine enough for placement, cheap enough to try every start on every route.
      var t = 0
      while t < step.durationSec {
        let dt = min(5, step.durationSec - t)
        let fraction = Double(t) / Double(max(1, step.durationSec))
        let target = step.allOut ? 1.5 : step.powerLow + (step.powerHigh - step.powerLow) * fraction
        let grade = route.smoothedGrade(at: distance)
        let onClimb = route.climb(near: distance, within: 0) != nil
        // One-second physics inside each step: five-second Euler steps oscillate at climbing speeds and overshoot.
        var covered = 0.0
        for _ in 0..<dt {
          speed = physics.advance(speed: speed, power: target * ftp, grade: grade, dt: 1)
          covered += speed
        }
        if isHard {
          hard += Double(dt)
          if onClimb { hardOnClimb += Double(dt) }
          if route.steadySection(at: distance) != nil { hardOnSteadyStretch += Double(dt) }
        } else {
          easy += Double(dt)
          if onClimb { easyOnClimb += Double(dt) }
        }
        distance += covered
        t += dt
      }
      placements.append(Placement(startM: begin, endM: distance, target: step.target, isHard: isHard))
    }
    self.placements = placements
    self.sprints = sprints
    sprintsOnSegments = onSegments
    hardOnClimbs = hard > 0 ? hardOnClimb / hard : 0
    hardOnSteady = hard > 0 ? hardOnSteadyStretch / hard : 0
    easyOnClimbs = easy > 0 ? easyOnClimb / easy : 0
  }

  /// The route and start that fit the workout best (see `suggestions`).
  public static func best(for template: WorkoutTemplate, ftp: Double, physics: RidePhysics,
                          routes: [Route] = RouteLibrary.rideable) -> RouteWorkout? {
    suggestions(for: template, ftp: ftp, physics: physics, routes: routes, limit: 1).first?.workout
  }

  public var distanceM: Double { (placements.last?.endM ?? startM) - startM }
  public var fitsOneLap: Bool { distanceM <= route.lengthM }

  /// More hard time on climbs wins; then more of it on steady stretches; then less easy time crawling up climbs; then
  /// fitting in a lap.
  func isBetter(than other: RouteWorkout) -> Bool {
    if abs(hardOnClimbs - other.hardOnClimbs) > 0.01 { return hardOnClimbs > other.hardOnClimbs }
    if abs(hardOnSteady - other.hardOnSteady) > 0.01 { return hardOnSteady > other.hardOnSteady }
    if abs(easyOnClimbs - other.easyOnClimbs) > 0.01 { return easyOnClimbs < other.easyOnClimbs }
    return fitsOneLap && !other.fitsOneLap
  }
}
