// Domain/TrainingStore+Breaks.swift
// Zephyr
//
// Readiness's offers for today's plan, and checking in sick, injured or travelling: the plan pauses, then eases back.

import Foundation
import ZephyrKit

extension TrainingStore {
    /// Low readiness on a quality day: where the session would move, offered, never done unasked.
    var readinessMove: ReadinessMove? {
        guard let move = todayAnswer?.advice.move, todayAnswer?.date == ISO8601.day(now()), session(id: move.sessionId)?.status == .planned
        else { return nil }
        return move
    }

    /// A fresh "Great" day: a longer easy ride today, offered, never added unasked.
    var addedLoad: AddedLoadOffer? {
        guard let added = todayAnswer?.advice.addedLoad, todayAnswer?.date == ISO8601.day(now()),
              dismissedAddedLoadDay != ISO8601.day(now()) else { return nil }
        return added
    }

    func acceptAddedLoad(_ added: AddedLoadOffer) async { await ask(.makeLonger(sessionID: added.sessionId)) }

    func acceptReadinessMove(_ move: ReadinessMove) async { await ask(.moveForReadiness(sessionID: move.sessionId)) }

    func declineAddedLoad() { dismissedAddedLoadDay = ISO8601.day(now()) }

    /// The backend's one-tap alternatives for an outdoor session the weather rules out; indoors at least, with a trainer.
    func swapOptions(for session: PlannedSession) -> [SwapOption] {
        if let swap = todayAnswer?.weather.first(where: { $0.sessionId == session.id }) { return swap.options }
        return session.isOutdoorRide && session.status == .planned && profile.hasSmartTrainer ? [.indoor] : []
    }

    /// The break running today, if the rider checked in sick, injured or travelling and isn't back yet.
    var ongoingBreak: PlanBreak? { profile.ongoingBreak }

    /// Pauses the plan from today: this week's remaining sessions are skipped, not missed, until the rider is back.
    func startBreak(_ reason: BreakReason) async { await ask(.startBreak(reason)) }

    /// Back from a break: the rest of this week and the weeks after re-plan with the return ramp.
    func endBreak() async { await ask(.endBreak) }

    /// Readiness leaves the days the rider marked off out of its health baselines.
    var breakDays: Set<String> { profile.breakDays(through: now()) }
}
