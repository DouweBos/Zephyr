// Domain/TrainingStore+RiderProfile.swift
// Zephyr
//
// The rider's power profile from the last 90 days, and "Train my limiter", which leans the plan towards its limiter.

import Foundation
import ZephyrKit

extension TrainingStore {
    var riderProfile: RiderProfile {
        let knownFTP = profile.ftpOverride ?? (estimate.eFTP > 0 ? estimate.eFTP : nil)
        return RiderProfile.assess(activities: activities, weightKg: profile.weightKg, ftp: knownFTP, now: now())
    }

    var trainsLimiter: Bool { profile.trainsLimiter == true }

    /// Turns "Train my limiter" on or off, re-planning from today like any settings change.
    func setTrainsLimiter(_ on: Bool) {
        let focus = on ? riderProfile.limiter?.focus : nil
        updateProfile {
            $0.trainsLimiter = on ? true : nil
            $0.limiterFocus = focus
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
