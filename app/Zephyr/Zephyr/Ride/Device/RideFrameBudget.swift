// Ride/Device/RideFrameBudget.swift
// Zephyr
//
// Whether Auto's 60 Hz is holding: a device that misses its 16.7 ms deadline on more than a tenth of the refreshes
// over 30 s rides at a locked 30 instead, and tries 60 again only after a long steady spell with headroom.

import Foundation

struct RideFrameBudget: Equatable {
    /// The rolling window the miss rate is measured over, and the share of refreshes missed that drops to 30.
    /// A device that holds 60 misses well under 2% (the odd system hitch, a town streaming in); at 10% it judders about
    /// six times a second, all the time, where a locked 30 would be even.
    static let window: TimeInterval = 30
    static let missLimit = 0.10
    /// The steady spell at 30 before 60 is tried again, doubled each time 60 fails again (to `maxSteady`), so it never
    /// flip-flops; steady means 95% of frames with their work under 10 ms and on time.
    static let steady: TimeInterval = 5 * 60
    static let maxSteady: TimeInterval = 40 * 60
    static let headroom: TimeInterval = 0.010
    static let steadyShare = 0.95
    /// A gap this long is a pause (the app in the background, a cut), not missed refreshes.
    static let pause: TimeInterval = 0.25

    /// Whether Auto is held at 30 for pacing.
    private(set) var holdsThirty = false
    /// How many times it has dropped to 30 this ride.
    private(set) var drops = 0
    private var droppedThermal = ProcessInfo.ThermalState.nominal
    private var buckets: [Bucket] = []

    /// A second's refreshes: how many the frames spanned and how many of those were bad (missed at 60; slow or late at 30).
    private struct Bucket: Equatable {
        var second: Int
        var total = 0
        var bad = 0
    }

    /// The steady spell needed before 60 is tried again.
    var steadyNeeded: TimeInterval { min(Self.maxSteady, Self.steady * pow(2, Double(max(0, drops - 1)))) }

    /// One refresh at `rate` Hz (the rate Auto is locked to now): `gap` since the last, `work` the frame's own time,
    /// at `now` seconds. Returns true when the hold changed.
    @discardableResult
    mutating func record(gap: TimeInterval, work: TimeInterval, rate: Int, now: TimeInterval,
                         thermal: ProcessInfo.ThermalState) -> Bool {
        guard gap > 0, gap < Self.pause else { return false }
        let frame = 1 / Double(rate)
        let spanned = max(1, Int((gap / frame).rounded()))
        let bad = holdsThirty ? (work >= Self.headroom || spanned > 1 ? spanned : 0) : spanned - 1
        add(total: spanned, bad: bad, at: now)
        if holdsThirty {
            guard covered(now) >= steadyNeeded, badShare <= 1 - Self.steadyShare,
                  thermal.rawValue <= droppedThermal.rawValue else { return false }
            holdsThirty = false
        } else {
            guard covered(now) >= Self.window, badShare > Self.missLimit else { return false }
            holdsThirty = true
            drops += 1
            droppedThermal = thermal
        }
        buckets.removeAll()
        return true
    }

    /// The rate changed for another reason (the tier, the setting): what was measured at the old one no longer counts.
    mutating func restart() {
        buckets.removeAll()
    }

    private var span: TimeInterval { holdsThirty ? steadyNeeded : Self.window }

    private mutating func add(total: Int, bad: Int, at now: TimeInterval) {
        let second = Int(now.rounded(.down))
        if buckets.last?.second == second {
            buckets[buckets.count - 1].total += total
            buckets[buckets.count - 1].bad += bad
        } else {
            buckets.append(Bucket(second: second, total: total, bad: bad))
        }
        let oldest = second - Int(span)
        if let first = buckets.firstIndex(where: { $0.second >= oldest }), first > 0 { buckets.removeFirst(first) }
    }

    /// How much of the span the measurements cover, in seconds.
    private func covered(_ now: TimeInterval) -> TimeInterval {
        guard let first = buckets.first else { return 0 }
        return now - Double(first.second)
    }

    private var badShare: Double {
        let total = buckets.reduce(0) { $0 + $1.total }
        return total == 0 ? 0 : Double(buckets.reduce(0) { $0 + $1.bad }) / Double(total)
    }
}
