import Foundation

extension Fixtures {
  /// Zephyr Ride laps among the indoor fixture rides of the last six weeks, so route badges have something to show.
  public static func zephyrRouteRides(_ activities: [Activity], routeIDs: [String], endingAt end: Date = .now) -> [Activity] {
    var index = 0
    let since = end.addingTimeInterval(-42 * 86_400)
    return activities.map { activity in
      guard activity.source == .zwift, activity.startDate >= since, !routeIDs.isEmpty else { return activity }
      var ride = activity
      ride.source = .zephyr
      ride.name = activity.name.replacingOccurrences(of: "Zwift - ", with: "")
      ride.routeID = routeIDs[index % routeIDs.count]
      index += 1
      return ride
    }
  }
}
