// Domain/AppSession+Readiness.swift
// Zephyr
//
// The readiness card's and Today's answers: a break off the bike, coming back, and a longer ride on a great day.

import Foundation
import ZephyrKit

extension AppSession {
    func startBreak(_ reason: BreakReason) {
        training.startBreak(reason)
        Haptics.play(.tap)
        show("Plan paused while you're \(reason.phrase). Get well soon.")
    }

    func endBreak() {
        let eases = training.ongoingBreak.map { $0.daysOff(today: training.now()) >= ReturnRamp.minimumDaysOff } ?? false
        training.endBreak()
        show(eases ? "Welcome back. The next days ease you back in." : "Welcome back. Your plan picks up as it was.")
    }

    func acceptAddedLoad(_ added: ReadinessAdvice.AddedLoad) {
        training.acceptAddedLoad(added)
        show("Today's ride is \(added.extraMinutes) minutes longer.")
    }

    func declineAddedLoad() { training.declineAddedLoad() }

    /// Opens a session from a screen without a session stack of its own (Shape your training): Plan pushes it.
    func showSession(_ id: String) {
        if selectedTab != .today && selectedTab != .plan { select(.plan) }
        openSession(id)
    }
}
