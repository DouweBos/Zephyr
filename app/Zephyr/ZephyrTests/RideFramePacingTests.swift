// ZephyrTests/RideFramePacingTests.swift
// Zephyr
//
// The fixed frame rate an iPad or iPhone rides at: the rate per tier and setting, the even stepping and the tier's hold.

import Foundation
import Testing
@testable import Zephyr

struct RideFramePacingTests {
    @Test func theRateFollowsTheTierOrTheRidersSetting() {
        let tiers: [(RideQuality, Int)] = [(.full, 60), (.balanced, 60), (.saver, 30)]
        for (tier, auto) in tiers {
            #expect(RideFrameRate.auto.rate(quality: tier, thermal: .nominal) == auto)
            #expect(RideFrameRate.sixty.rate(quality: tier, thermal: .serious) == 60)
            #expect(RideFrameRate.thirty.rate(quality: tier, thermal: .nominal) == 30)
        }
        // Critical heat drops every setting to 30.
        for setting in RideFrameRate.allCases {
            #expect(setting.rate(quality: .saver, thermal: .critical) == 30)
        }
        // Only ever 60 or 30: nothing in between.
        let rates = Set(RideFrameRate.allCases.flatMap { s in tiers.map { s.rate(quality: $0.0, thermal: .nominal) } })
        #expect(rates == [60, 30])
    }

    @Test func theRideStepsByWholeFramesOfTheRate() {
        #expect(RideFrameRate.step(gap: 0.0166, rate: 60) == 1.0 / 60)
        #expect(RideFrameRate.step(gap: 0.0172, rate: 60) == 1.0 / 60, "jitter in the timestamp doesn't reach the ride")
        #expect(RideFrameRate.step(gap: 0.034, rate: 60) == 2.0 / 60, "a missed refresh steps two whole frames")
        #expect(RideFrameRate.step(gap: 0.0333, rate: 30) == 1.0 / 30)
        #expect(RideFrameRate.step(gap: 0.001, rate: 30) == 1.0 / 30)
        #expect(RideFrameRate.step(gap: 2, rate: 60) == 6.0 / 60, "a long stall is capped")
    }

    @Test func aTierChangesOnlyOnceTheHeatHasHeldThirtySeconds() {
        let start = Date(timeIntervalSinceReferenceDate: 0)
        var hold = RideTierHold(tier: .full)
        #expect(hold.update(.balanced, now: start) == .full)
        #expect(hold.due == start.addingTimeInterval(30))
        #expect(hold.update(.balanced, now: start.addingTimeInterval(29)) == .full)
        #expect(hold.update(.balanced, now: start.addingTimeInterval(30)) == .balanced)
        #expect(hold.due == nil)
        // Flickering back and forth never changes it: each flip starts the wait again.
        var t = start.addingTimeInterval(40)
        for i in 0..<20 {
            hold.update(i.isMultiple(of: 2) ? .saver : .balanced, now: t)
            t = t.addingTimeInterval(10)
        }
        #expect(hold.tier == .balanced)
        // A Saver reading held 30 s applies; critical heat applies at once.
        hold.update(.saver, now: t)
        #expect(hold.update(.saver, now: t.addingTimeInterval(31)) == .saver)
        var hot = RideTierHold(tier: .full)
        #expect(hot.update(.saver, now: start, immediate: true) == .saver)
    }
}
