import Foundation

/// A reminder to rate a strength session, 30 minutes after it ends: the session-RPE method takes the rating then, once
/// the last set no longer colours it [E8]. A rating given at Finish is asked again, to confirm or change.
public struct RatingReminder: Hashable, Sendable {
  public static let delay: TimeInterval = 30 * 60

  public let id: String
  public let title: String
  public let body: String
  public let link: URL
  public let fireDate: Date

  public static func id(for activityID: String) -> String { "rate-\(activityID)" }

  /// Nil for anything that isn't a strength session.
  public static func after(_ activity: Activity, finishedAt: Date) -> RatingReminder? {
    guard let log = activity.strength else { return nil }
    let body = log.sessionRPE.map { "You rated it \(Int($0.rounded())) at the end. Does that still hold? It sets the load." }
      ?? "Rate the whole session from 1 to 10. It sets the load."
    return RatingReminder(id: id(for: activity.id), title: "How hard was \(activity.name)?",
                          body: body, link: ZephyrLink.activity(id: activity.id).url,
                          fireDate: finishedAt.addingTimeInterval(delay))
  }
}
