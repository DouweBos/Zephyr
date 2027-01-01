// Ride/Device/RideFramePacing.swift
// Zephyr
//
// The fixed frame rate an iPad or iPhone rides at: 60 or 30 Hz, never wandering between them, chosen by the rider or
// by the quality tier, which changes only once the device's heat has held for a while.

import Foundation

/// The rider's "Frame rate" setting on an iPad or iPhone.
enum RideFrameRate: String, CaseIterable, Identifiable {
    case auto, sixty, thirty

    var id: Self { self }

    var title: String {
        switch self {
        case .auto: "Auto"
        case .sixty: "60 fps"
        case .thirty: "30 fps (battery saver)"
        }
    }

    /// The rate the display link is locked to: the setting's, Auto the tier's, or 30 while the device can't hold 60
    /// (`holdsThirty`, from `RideFrameBudget`); at critical heat always 30.
    func rate(quality: RideQuality, thermal: ProcessInfo.ThermalState, holdsThirty: Bool = false) -> Int {
        if thermal == .critical { return 30 }
        return switch self {
        case .auto: holdsThirty ? 30 : quality.frameRate
        case .sixty: 60
        case .thirty: 30
        }
    }

    /// Each rendered frame steps the ride by exactly this, so motion stays even.
    static func frameTime(_ rate: Int) -> Double { 1 / Double(rate) }

    /// The time a display refresh `gap` seconds after the last moves the ride on, in whole frames of `rate`: a missed
    /// refresh steps two frames' worth, never a fraction, so the pacing stays even and the ride keeps real time.
    static func step(gap: Double, rate: Int) -> Double {
        let frame = frameTime(rate)
        return frame * min(6, max(1, (gap / frame).rounded()))
    }
}

/// The quality tier with hysteresis: a new tier from the heat or Low Power Mode applies only once it has held for
/// `hold` seconds, so the frame rate doesn't flip back and forth; critical heat applies at once.
struct RideTierHold: Equatable {
    var hold: TimeInterval = 30
    private(set) var tier = RideQuality.full
    private var pending: (tier: RideQuality, since: Date)?

    init(hold: TimeInterval = 30, tier: RideQuality = .full) {
        self.hold = hold
        self.tier = tier
    }

    static func == (a: RideTierHold, b: RideTierHold) -> Bool {
        a.tier == b.tier && a.pending?.tier == b.pending?.tier && a.pending?.since == b.pending?.since
    }

    /// When the waiting tier will apply, if one is waiting.
    var due: Date? { pending.map { $0.since.addingTimeInterval(hold) } }

    /// The tier as `raw` reads at `now`; `immediate` (critical heat) skips the wait.
    @discardableResult
    mutating func update(_ raw: RideQuality, now: Date, immediate: Bool = false) -> RideQuality {
        if raw == tier {
            pending = nil
        } else if immediate {
            (tier, pending) = (raw, nil)
        } else if let waiting = pending, waiting.tier == raw {
            if now >= waiting.since.addingTimeInterval(hold) { (tier, pending) = (raw, nil) }
        } else {
            pending = (raw, now)
        }
        return tier
    }
}
