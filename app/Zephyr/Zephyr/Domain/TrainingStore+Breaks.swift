// Domain/TrainingStore+Breaks.swift
// Zephyr
//
// Readiness suggestions for today's plan, and checking in sick, injured or travelling: the plan pauses, then eases back.

import Foundation
import ZephyrKit

extension TrainingStore {
    /// Low readiness on a quality day: where the session would move, offered, never done unasked.
    var readinessMove: ReadinessAdvice.Move? {
        guard let week = currentWeek else { return nil }
        return ReadinessAdvice.move(week: week, today: now(), readiness: readiness?.level, profile: profile)
    }

    /// A fresh "Great" day: a longer easy ride today, offered, never added unasked.
    var addedLoad: ReadinessAdvice.AddedLoad? {
        guard let week = currentWeek, dismissedAddedLoadDay != ISO8601.day(now()) else { return nil }
        return ReadinessAdvice.addedLoad(week: week, today: now(), feeling: todaysFeeling, readiness: readiness?.level,
                                         profile: profile)
    }

    func acceptAddedLoad(_ added: ReadinessAdvice.AddedLoad) {
        guard let week = currentWeek else { return }
        update(ReadinessAdvice.apply(added, to: week))
    }

    func declineAddedLoad() { dismissedAddedLoadDay = ISO8601.day(now()) }

    /// The break running today, if the rider checked in sick, injured or travelling and isn't back yet.
    var ongoingBreak: PlanBreak? { profile.ongoingBreak }

    /// Pauses the plan from today: this week's remaining sessions are skipped, not missed, until the rider is back.
    func startBreak(_ reason: BreakReason) {
        updateProfile { $0.startBreak(reason, on: now()) }
        refreshPlan()
    }

    /// Back from a break: the rest of this week and the weeks after re-plan with the return ramp.
    func endBreak() {
        updateProfile { $0.endBreak(on: now()) }
        refreshPlan()
    }

    /// Readiness leaves the days the rider marked off out of its health baselines.
    var breakDays: Set<String> { profile.breakDays(through: now()) }
}
