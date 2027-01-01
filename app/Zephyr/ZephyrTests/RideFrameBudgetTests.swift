// ZephyrTests/RideFrameBudgetTests.swift
// Zephyr
//
// Auto's drop to 30 when a device can't hold 60: the 30 s window, the 10% threshold and the way back.

import Foundation
import Testing
@testable import Zephyr

struct RideFrameBudgetTests {
    private static let frame60 = 1.0 / 60, frame30 = 1.0 / 30

    /// Refreshes at 60 for `seconds` from `start`, every `missEvery`th one a missed refresh (a 33 ms gap).
    @discardableResult
    private func ride60(_ budget: inout RideFrameBudget, from start: Double, seconds: Double, missEvery: Int?,
                        thermal: ProcessInfo.ThermalState = .nominal) -> (changedAt: Double?, end: Double) {
        var t = start, i = 0, changed: Double?
        while t < start + seconds {
            i += 1
            let gap = missEvery.map { i.isMultiple(of: $0) } == true ? 2 * Self.frame60 : Self.frame60
            t += gap
            if budget.record(gap: gap, work: 0.02, rate: 60, now: t, thermal: thermal), changed == nil { changed = t }
        }
        return (changed, t)
    }

    /// Refreshes held at 30 for `seconds`, with `work` a frame.
    @discardableResult
    private func ride30(_ budget: inout RideFrameBudget, from start: Double, seconds: Double, work: Double,
                        thermal: ProcessInfo.ThermalState = .nominal) -> (changedAt: Double?, end: Double) {
        var t = start, changed: Double?
        while t < start + seconds {
            t += Self.frame30
            if budget.record(gap: Self.frame30, work: work, rate: 30, now: t, thermal: thermal), changed == nil { changed = t }
        }
        return (changed, t)
    }

    @Test func aDeviceMissingATenthOfItsRefreshesForThirtySecondsDropsTo30() {
        // One refresh in eight missed: 2 of 18 spanned, about 11%.
        var budget = RideFrameBudget()
        let run = ride60(&budget, from: 0, seconds: 40, missEvery: 8)
        let at = run.changedAt ?? 0
        #expect(budget.holdsThirty && budget.drops == 1)
        #expect(at >= 30 && at < 32, "it waits for the whole window, then drops")
    }

    @Test func underTheThresholdItHolds60() {
        // One in twelve missed: about 8%, under 10%.
        var budget = RideFrameBudget()
        ride60(&budget, from: 0, seconds: 120, missEvery: 12)
        #expect(!budget.holdsThirty)
        // A device that holds 60 with the odd hitch never drops.
        var steady = RideFrameBudget()
        ride60(&steady, from: 0, seconds: 120, missEvery: 200)
        #expect(!steady.holdsThirty)
    }

    @Test func theWindowRollsSoOnlyTheLastThirtySecondsCount() {
        var budget = RideFrameBudget()
        // A bad 10 s burst (a town streaming in), then clean frames: it never reaches 10% over a full window.
        ride60(&budget, from: 0, seconds: 10, missEvery: 4)
        let clean = ride60(&budget, from: 10, seconds: 100, missEvery: nil)
        #expect(!budget.holdsThirty, "a burst shorter than the window doesn't drop it")
        // Misses long gone don't count: 30 s of bad frames later drops it, counted on their own.
        let later = ride60(&budget, from: clean.end, seconds: 40, missEvery: 5)
        #expect(budget.holdsThirty)
        #expect((later.changedAt ?? 0) - clean.end < 32)
        // A pause (the app in the background) isn't missed refreshes.
        var paused = RideFrameBudget()
        for second in 0..<60 { paused.record(gap: 2, work: 0.002, rate: 60, now: Double(second) * 2, thermal: .nominal) }
        #expect(!paused.holdsThirty)
    }

    @Test func itTries60AgainOnlyAfterALongSteadySpellAndNeverFlipFlops() {
        var budget = RideFrameBudget()
        let drop = ride60(&budget, from: 0, seconds: 31, missEvery: 4)
        #expect(budget.holdsThirty)
        // Four minutes of easy frames aren't enough; five are.
        let early = ride30(&budget, from: drop.end, seconds: 240, work: 0.004)
        #expect(budget.holdsThirty && early.changedAt == nil)
        let back = ride30(&budget, from: early.end, seconds: 90, work: 0.004)
        #expect(!budget.holdsThirty)
        #expect((back.changedAt ?? 0) - drop.end >= RideFrameBudget.steady - 1)
        // Dropping again doubles the spell it needs, so a device on the edge doesn't keep flipping.
        let again = ride60(&budget, from: back.end, seconds: 31, missEvery: 4)
        #expect(budget.holdsThirty && budget.drops == 2 && budget.steadyNeeded == 2 * RideFrameBudget.steady)
        ride30(&budget, from: again.end, seconds: RideFrameBudget.steady + 30, work: 0.004)
        #expect(budget.holdsThirty, "five minutes no longer do after a second drop")
    }

    @Test func frameWorkWithoutHeadroomOrWorseHeatKeepsIt30() {
        var budget = RideFrameBudget()
        let drop = ride60(&budget, from: 0, seconds: 31, missEvery: 4, thermal: .fair)
        // Frames at 30 that take 14 ms: not the headroom 60 needs.
        let busy = ride30(&budget, from: drop.end, seconds: 600, work: 0.014, thermal: .fair)
        #expect(budget.holdsThirty)
        // Easy frames, but hotter than when it dropped.
        let hot = ride30(&budget, from: busy.end, seconds: 600, work: 0.004, thermal: .serious)
        #expect(budget.holdsThirty)
        // As cool as it was: back to 60.
        ride30(&budget, from: hot.end, seconds: 30, work: 0.004, thermal: .fair)
        #expect(!budget.holdsThirty)
    }

    @Test func onlyAutoDropsAndCriticalHeatStillWins() {
        #expect(RideFrameRate.auto.rate(quality: .full, thermal: .nominal, holdsThirty: true) == 30)
        #expect(RideFrameRate.auto.rate(quality: .full, thermal: .nominal, holdsThirty: false) == 60)
        // An explicit 60 isn't overridden by pacing, only by critical heat.
        #expect(RideFrameRate.sixty.rate(quality: .full, thermal: .nominal, holdsThirty: true) == 60)
        #expect(RideFrameRate.sixty.rate(quality: .full, thermal: .critical, holdsThirty: false) == 30)
    }
}
