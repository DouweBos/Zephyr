// Domain/TrainingStore+RiderProfile.swift
// Zephyr
//
// The rider's power profile from the last 90 days, and "Train my limiter", which leans the plan towards its limiter.

import Foundation
import ZephyrKit

extension TrainingStore {
    var riderProfile: RiderProfile {
        let knownFTP = profile.ftpOverride ?? (estimate.eFTP > 0 ? estimate.eFTP : nil)
        let handSet = profile.ftpOverride.flatMap { ftp in profile.ftpSetAt.map { (watts: ftp, date: $0) } }
        return RiderProfile.assess(activities: activities, weightKg: profile.weightKg, ftp: knownFTP, sex: profile.sex,
                                   handSetFTP: handSet, now: now())
    }

    var trainsLimiter: Bool { profile.trainsLimiter == true }
    /// "Train my limiter" switched itself off at the end of its block; the toggle says so until it's touched.
    var limiterEnded: Bool { profile.limiterEnded == true }

    /// Turns "Train my limiter" on for the rest of this block, or off, re-planning from today like any settings change.
    func setTrainsLimiter(_ on: Bool) {
        let focus = on ? riderProfile.limiter?.focus : nil
        let blockEnd = TrainingBias.blockEnd(anchor: plan.anchor, today: now())
        updateProfile {
            $0.trainsLimiter = on ? true : nil
            $0.limiterFocus = focus
            $0.limiterUntil = on ? blockEnd : nil
            $0.limiterEnded = nil
        }
    }

    /// New rides can move the limiter; the plan follows it from today, only when it changed.
    func refreshLimiter() {
        guard trainsLimiter else { return }
        let focus = riderProfile.limiter?.focus
        guard focus != profile.limiterFocus else { return }
        updateProfile { $0.limiterFocus = focus }
    }
}
