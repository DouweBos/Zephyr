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

    /// The backend says whether the next days ease the rider back in.
    func endBreak() async {
        guard let applied = await training.ask(.endBreak) else { return }
        show(applied.notice ?? "Welcome back.")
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
