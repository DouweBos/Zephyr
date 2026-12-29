// Domain/AppSession+Onboarding.swift
// Zephyr
//
// Where onboarding starts from.

import Foundation
import ZephyrKit

extension AppSession {
    /// Where onboarding starts: a chosen sample plan's focus and hours, or the defaults.
    var onboardingSeed: AthleteProfile {
        var profile = training.onboarded ? training.profile : AthleteProfile()
        if let pendingSample {
            profile.focus = pendingSample.focus
            profile.weeklyHours = pendingSample.hours
        }
        return profile
    }
}
