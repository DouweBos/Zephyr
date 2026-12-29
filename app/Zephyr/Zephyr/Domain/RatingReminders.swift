// Domain/RatingReminders.swift
// Zephyr
//
// Local notifications asking the rider to rate a strength session 30 minutes after it ends; tapping one opens the
// session. The mock only records them.

import Foundation
import UserNotifications
import ZephyrKit

@MainActor
protocol RatingReminding: AnyObject {
    /// Called with the reminder's link when the rider taps it.
    var onOpen: ((URL) -> Void)? { get set }
    func schedule(_ reminder: RatingReminder)
    func cancel(id: String)
}

@MainActor
final class MockRatingReminders: RatingReminding {
    var onOpen: ((URL) -> Void)?
    private(set) var scheduled: [RatingReminder] = []

    func schedule(_ reminder: RatingReminder) {
        scheduled.removeAll { $0.id == reminder.id }
        scheduled.append(reminder)
    }

    func cancel(id: String) { scheduled.removeAll { $0.id == id } }
}

@MainActor
final class NotificationRatingReminders: NSObject, RatingReminding, UNUserNotificationCenterDelegate {
    /// One for the app, as the notification center has one delegate; the rider riding now takes `onOpen`.
    static let shared = NotificationRatingReminders()

    var onOpen: ((URL) -> Void)?
    private let center = UNUserNotificationCenter.current()

    override private init() {
        super.init()
        center.delegate = self
    }

    func schedule(_ reminder: RatingReminder) {
        let content = UNMutableNotificationContent()
        content.title = reminder.title
        content.body = reminder.body
        content.userInfo = ["link": reminder.link.absoluteString]
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, reminder.fireDate.timeIntervalSinceNow), repeats: false)
        let request = UNNotificationRequest(identifier: reminder.id, content: content, trigger: trigger)
        let center = center
        // Asked the first time a reminder is due, when the rider has just finished a session and sees why.
        Task {
            guard (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
            try? await center.add(request)
        }
    }

    func cancel(id: String) {
        center.removePendingNotificationRequests(withIdentifiers: [id])
        center.removeDeliveredNotifications(withIdentifiers: [id])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let link = (response.notification.request.content.userInfo["link"] as? String).flatMap(URL.init(string:)) else { return }
        await MainActor.run { onOpen?(link) }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
