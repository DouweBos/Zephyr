import Foundation

/// A route offered for a workout, with why it fits: climbs under the hard intervals, or flat roads for an easy ride.
nonisolated public struct RouteSuggestion: Hashable, Sendable, Identifiable {
  public enum Fit: Hashable, Sendable {
    /// The share of the hard-interval time that lands on climbs.
    case climbs(share: Double)
    /// Metres climbed per kilometre of the ride.
    case flat(gainPerKm: Double)
    /// Flat, with this many of the workout's all-out sprints starting on a sprint segment.
    case sprints(landed: Int, of: Int, gainPerKm: Double)
  }

  public let workout: RouteWorkout
  public let fit: Fit

  public var id: String { workout.route.id }
  public var route: Route { workout.route }
}

nonisolated extension RouteWorkout {
  /// A workout wants climbs when it has at least this much hard time (sweet spot and up, or all out); less, and it's an
  /// easy ride that wants flat roads, however short its sprints.
  public static let climbingHardSec = 180

  /// Climbs this steep are walls, kept off an easy ride's route, as is any climb with cobbles on it.
  public static let easyWallGrade = 0.04
  /// Cobbles on at least this much of a climb make it a cobbled climb.
  public static let cobbledClimbM = 100.0

  public static func wantsClimbs(_ template: WorkoutTemplate) -> Bool {
    hardSeconds(template.steps(for: .indoor)) >= climbingHardSec
  }

  static func hardSeconds(_ steps: [WorkoutStep]) -> Int {
    steps.filter { $0.allOut || $0.target >= hardTarget }.reduce(0) { $0 + $1.durationSec }
  }

  /// The routes that fit a workout best, best first: for hard workouts the most hard time on climbs (then on their
  /// steady stretches, then one that fits in a lap); for easy ones the least climbing per kilometre, ridden or round the whole loop, so the power and the group stay even.
  public static func suggestions(for template: WorkoutTemplate, ftp: Double, physics: RidePhysics,
                                 routes: [Route] = RouteLibrary.rideable, limit: Int = 3) -> [RouteSuggestion] {
    let steps = template.steps(for: .indoor)
    let climbs = hardSeconds(steps) >= climbingHardSec
    // An easy ride never meets a wall (no climb averaging `easyWallGrade` or more, no cobbled climb), unless the
    // rider picked the route themselves.
    let candidates = climbs || routes.count == 1 ? routes : routes.filter { !hasWall($0) }
    let ranked: [RouteSuggestion] = candidates.compactMap { route in
      if climbs {
        let best = bestStart(steps: steps, ftp: ftp, physics: physics, route: route)
        return best.map { RouteSuggestion(workout: $0, fit: .climbs(share: $0.hardOnClimbs)) }
      }
      // The whole loop counts too: a short spin shouldn't win a climb's route on its flat approach.
      let workout = sprintStart(steps: steps, ftp: ftp, physics: physics, route: route)
        ?? RouteWorkout(steps: steps, ftp: ftp, physics: physics, route: route, startM: 0)
      let gain = max(workout.gainPerKm, route.gainM / (route.lengthM / 1000))
      guard workout.sprintsOnSegments > 0 else { return RouteSuggestion(workout: workout, fit: .flat(gainPerKm: gain)) }
      return RouteSuggestion(workout: workout, fit: .sprints(landed: workout.sprintsOnSegments, of: workout.sprints, gainPerKm: gain))
    }
    return ranked.sorted { a, b in
      switch (a.fit, b.fit) {
      case (.climbs, .climbs): a.workout.isBetter(than: b.workout)
      case (.sprints(let x, _, _), .sprints(let y, _, _)) where x != y: x > y
      case (.sprints, .flat): true
      case (.flat, .sprints): false
      case (.flat(let x), .flat(let y)) where abs(x - y) > 0.5: x < y
      default: a.workout.fitsOneLap && !b.workout.fitsOneLap
      }
    }.prefix(limit).map { $0 }
  }

  /// For an easy workout with all-out sprints, the start that puts the most of them on the route's sprint segments;
  /// nil without sprints or sprint segments.
  static func sprintStart(steps: [WorkoutStep], ftp: Double, physics: RidePhysics, route: Route) -> RouteWorkout? {
    guard steps.contains(where: \.allOut), route.segments.contains(where: { $0.segment.kind == .sprint }) else { return nil }
    var best: RouteWorkout?
    for start in stride(from: 0, to: route.lengthM, by: sprintStartStepM) {
      let candidate = RouteWorkout(steps: steps, ftp: ftp, physics: physics, route: route, startM: start)
      if candidate.sprintsOnSegments > best?.sprintsOnSegments ?? 0 { best = candidate }
    }
    return best
  }

  /// Sprint segments are 400–520 m, so starts are tried closer together than for climbs.
  static let sprintStartStepM = 100.0

  /// A climb averaging `easyWallGrade` or more, or with `cobbledClimbM` of cobbles on it.
  public static func hasWall(_ route: Route) -> Bool {
    route.climbs.contains { climb in
      climb.averageGrade >= easyWallGrade || route.surfaces.reduce(0) { total, stretch in
        guard stretch.surface == .cobbles else { return total }
        return total + max(0, min(stretch.endM, climb.endM) - max(stretch.startM, climb.startM))
      } >= cobbledClimbM
    }
  }

  /// The start on one route that puts the most hard time on climbs; ties go to the steadier, then to one that fits a lap.
  static func bestStart(steps: [WorkoutStep], ftp: Double, physics: RidePhysics, route: Route) -> RouteWorkout? {
    var best: RouteWorkout?
    for start in stride(from: 0, to: route.lengthM, by: startStepM) {
      let candidate = RouteWorkout(steps: steps, ftp: ftp, physics: physics, route: route, startM: start)
      guard let current = best else { best = candidate; continue }
      if candidate.isBetter(than: current) { best = candidate }
    }
    return best
  }

  /// Climbing over the distance the workout covers, per kilometre, laps included.
  public var gainPerKm: Double {
    guard distanceM > 0 else { return 0 }
    var gain = 0.0, last = route.elevation(at: startM)
    for d in stride(from: startM + 50, through: startM + distanceM, by: 50) {
      let height = route.elevation(at: d)
      gain += max(0, height - last)
      last = height
    }
    return gain / (distanceM / 1000)
  }
}
