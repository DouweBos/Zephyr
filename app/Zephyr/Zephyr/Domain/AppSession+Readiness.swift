// Domain/AppSession+Readiness.swift
// Zephyr
//
// The readiness card's and Today's answers: a break off the bike, coming back, and a longer ride on a great day.

import Foundation
import ZephyrKit

extension AppSession {
    func startBreak(_ reason: BreakReason) async {
        Haptics.play(.tap)
        guard await training.ask(.startBreak(reason)) != nil else { return }
        show("Plan paused while you're \(reason.phrase). Get well soon.")
    }

    func endBreak() async {
        let eases = training.ongoingBreak.map { $0.daysOff(today: training.now()) >= ReturnRamp.minimumDaysOff } ?? false
        guard await training.ask(.endBreak) != nil else { return }
        show(eases ? "Welcome back. The next days ease you back in." : "Welcome back. Your plan picks up as it was.")
    }

    func acceptAddedLoad(_ added: AddedLoadOffer) async {
        guard await training.ask(.makeLonger(sessionID: added.sessionId)) != nil else { return }
        show("Today's ride is \(added.extraMinutes) minutes longer.")
    }

    func declineAddedLoad() { training.declineAddedLoad() }

    /// Opens a session from a screen without a session stack of its own (Shape your training): Plan pushes it.
    func showSession(_ id: String) {
        if selectedTab != .today && selectedTab != .plan { select(.plan) }
        openSession(id)
    }
}
