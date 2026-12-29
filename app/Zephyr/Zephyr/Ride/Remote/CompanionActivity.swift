// Ride/Remote/CompanionActivity.swift
// Zephyr
//
// The Mac's ride as a Live Activity on the iPhone: started when the companion first hears the ride, updated as its
// numbers arrive (at once for a new interval, otherwise every couple of seconds), ended with the ride. Off to the
// background, it keeps the link a little longer so the lock screen stays current, and its push token lets the Mac keep
// it current through the Worker once the link goes; a no-op on the Mac.

import Foundation
import ZephyrKit
#if os(iOS)
import ActivityKit
import UIKit
#endif

@MainActor
final class CompanionActivity {
    /// How long a finished ride stays on the lock screen.
    static let finishedLingers: TimeInterval = 10 * 60
    /// The lock screen marks the numbers stale this long after the last update.
    static let staleAfter: TimeInterval = 20
    /// Told each push token iOS issues for the activity, as hex.
    var onPushToken: (String) -> Void = { _ in }

    #if os(iOS)
    private var activity: ActivityKit.Activity<CompanionActivityAttributes>?
    private var rideID: String?
    private var sent: CompanionLiveState?
    private var sentAt = Date.distantPast
    private var background: UIBackgroundTaskIdentifier = .invalid
    #endif

    /// The companion's latest status, or nil when the Mac's ride has gone.
    func show(_ status: RideRemoteStatus?, now: Date = .now) {
        #if os(iOS)
        guard let status, let id = status.rideID else { return end(dismissal: .immediate) }
        if id != rideID { end(dismissal: .immediate) }
        let state = CompanionLiveState(status: status, now: now)
        if activity == nil {
            // A ride already over when first heard isn't worth starting for; nor can one start from the background.
            guard status.phase != .finished, UIApplication.shared.applicationState == .active,
                  ActivityAuthorizationInfo().areActivitiesEnabled else { return }
            activity = Self.request(CompanionActivityAttributes(rideID: id),
                                    content: .init(state: state, staleDate: now.addingTimeInterval(Self.staleAfter)))
            watchPushTokens()
            rideID = id
            sent = state
            sentAt = now
            return
        }
        guard state.isWorthShowing(over: sent, sentAt: sentAt, now: now) else { return }
        let shown = state.keepingClocks(of: sent)
        sent = shown
        sentAt = now
        let content = ActivityContent(state: shown, staleDate: now.addingTimeInterval(Self.staleAfter))
        guard let activity else { return }
        if status.phase == .finished {
            Task { await activity.end(ActivityContent(state: shown, staleDate: nil), dismissalPolicy: .after(now + Self.finishedLingers)) }
            self.activity = nil
        } else {
            Task { await activity.update(content) }
        }
        #endif
    }

    /// Off to the background: with a ride on the lock screen the link stays up while iOS allows, then `suspend` runs;
    /// without one it runs now.
    func keepAlive(_ suspend: @escaping @MainActor () -> Void) {
        #if os(iOS)
        guard activity != nil, background == .invalid else { return suspend() }
        background = UIApplication.shared.beginBackgroundTask(withName: "Companion link") { [weak self] in
            MainActor.assumeIsolated {
                suspend()
                self?.endKeepAlive()
            }
        }
        if background == .invalid { suspend() }
        #else
        suspend()
        #endif
    }

    /// Back in the foreground.
    func endKeepAlive() {
        #if os(iOS)
        guard background != .invalid else { return }
        UIApplication.shared.endBackgroundTask(background)
        background = .invalid
        #endif
    }

    #if os(iOS)
    /// With a push token when the build can take pushes; a build without the push entitlement starts it without one.
    private static func request(_ attributes: CompanionActivityAttributes,
                                content: ActivityContent<CompanionLiveState>) -> ActivityKit.Activity<CompanionActivityAttributes>? {
        (try? ActivityKit.Activity.request(attributes: attributes, content: content, pushType: .token))
            ?? (try? ActivityKit.Activity.request(attributes: attributes, content: content))
    }

    private func watchPushTokens() {
        guard let activity else { return }
        Task { [weak self] in
            for await data in activity.pushTokenUpdates {
                self?.onPushToken(data.map { String(format: "%02x", $0) }.joined())
            }
        }
    }

    private func end(dismissal: ActivityUIDismissalPolicy) {
        rideID = nil
        sent = nil
        guard let activity else { return }
        self.activity = nil
        Task { await activity.end(nil, dismissalPolicy: dismissal) }
    }
    #endif
}
