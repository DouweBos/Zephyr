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

    /// Turns "Train my limiter" on for the rest of this block, or off; the backend re-plans from today.
    func setTrainsLimiter(_ on: Bool) async { await ask(.limiter(on: on)) }
}
