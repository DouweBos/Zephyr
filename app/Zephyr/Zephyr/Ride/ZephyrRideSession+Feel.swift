// Ride/ZephyrRideSession+Feel.swift
// Zephyr
//
// The trainer feel layer mid-ride: difficulty, descent feel, steady climb and virtual gears, which the engine applies to
// the grade it sends the trainer in SIM. The world's physics, the recording, an ERG target and the load never change.

import Foundation
import ZephyrKit

extension ZephyrRideSession {
    /// Kept for the ride's tests and readouts: the share of the grade the trainer simulates.
    var difficulty: Double { feel.difficulty }

    /// A new feel from the ride's controls or the phone, kept for the next ride unless `keep` is false (a test script).
    func setFeel(_ feel: TrainerFeel, keep: Bool = true) {
        self.feel = feel
        if keep { onFeelChange(feel) }
        if let json = Self.json(feel) { command(["do": "feel", "feel": json]) }
    }

    func setDifficulty(_ value: Double) {
        var feel = feel
        feel.difficulty = min(1, max(0, value))
        setFeel(feel)
    }

    /// One virtual gear harder or easier, felt at once; the engine says when it took (`shifted`).
    func shift(up: Bool) {
        guard canShift else { return }
        command(["do": "shift", "up": up])
    }
}
