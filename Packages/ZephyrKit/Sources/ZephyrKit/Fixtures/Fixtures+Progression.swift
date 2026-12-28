import Foundation

extension Fixtures {
  /// Weeks of plan before the one containing `end`, each reconciled with the history as it was ridden, so the mock
  /// has a past for the streak, perfect weeks and blocks to read. Nil without a catalog to plan from.
  public static func planHistory(activities: [Activity], weeks: Int = 8, endingAt end: Date = .now,
                                 calendar: Calendar = .training) -> TrainingPlan? {
    guard WorkoutLibrary.isLoaded,
          let first = calendar.date(byAdding: .day, value: -7 * weeks, to: calendar.startOfWeek(for: end)) else { return nil }
    var plan: TrainingPlan?
    for offset in 0..<weeks {
      guard let start = calendar.date(byAdding: .day, value: 7 * offset, to: first),
            let next = calendar.date(byAdding: .day, value: 7, to: start) else { continue }
      var extended = PlanGenerator.extend(plan, profile: athlete, fitness: 60, today: start, calendar: calendar)
      if let week = extended.week(containing: start) {
        let (reconciled, _) = Replanner.replan(week: week, activities: activities, today: next, profile: athlete, calendar: calendar)
        extended.update(reconciled)
      }
      plan = extended
    }
    return plan
  }

  /// Zephyr Ride laps among the indoor fixture rides of the last six weeks, so route badges have something to show.
  public static func zephyrRouteRides(_ activities: [Activity], routes: [Route], endingAt end: Date = .now) -> [Activity] {
    var index = 0
    let since = end.addingTimeInterval(-42 * 86_400)
    return activities.map { activity in
      guard activity.source == .zwift, activity.startDate >= since, !routes.isEmpty else { return activity }
      var ride = activity
      ride.source = .zephyr
      ride.name = activity.name.replacingOccurrences(of: "Zwift - ", with: "")
      let route = routes[index % routes.count]
      ride.routeID = route.id
      ride.distanceM = max(activity.distanceM ?? 0, route.lengthM)
      index += 1
      return ride
    }
  }
}
