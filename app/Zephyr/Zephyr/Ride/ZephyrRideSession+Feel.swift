// Ride/ZephyrRideSession+Feel.swift
// Zephyr
//
// The trainer feel layer mid-ride: difficulty, descent feel, steady climb and virtual gears. Only the grade sent to the
// trainer in SIM changes; the world's physics, the recording, an ERG target and the load never do.

import Foundation
import ZephyrKit

extension ZephyrRideSession {
    /// The trainer rides the road (SIM): no ERG target held, not paused, not finished.
    var ridesTheRoad: Bool { phase != .finished && !isPaused && player?.ergWatts == nil }
    /// Virtual gears shift the trainer only while it rides the road; in ERG the workout sets the power.
    var canShift: Bool { feel.virtualShifting && ridesTheRoad }
    /// The gear for the HUD and the phone, while shifting applies.
    var shownGear: Int? { canShift ? gears.gear : nil }
    /// Kept for the ride's tests and readouts: the share of the grade the trainer simulates.
    var difficulty: Double { feel.difficulty }

    /// A new feel from the ride's controls or the phone, kept for the next ride unless `keep` is false (a test script).
    func setFeel(_ feel: TrainerFeel, keep: Bool = true) {
        self.feel = feel
        if keep { onFeelChange(feel) }
        pushTrainer()
    }

    func setDifficulty(_ value: Double) {
        var feel = feel
        feel.difficulty = min(1, max(0, value))
        setFeel(feel)
    }

    /// Notes the gear each second it differs from the last noted, while it sets the trainer: the second just recorded.
    func recordGear() {
        guard let gear = shownGear, gear != gearChanges.last?.gear else { return }
        gearChanges.append(GearChange(second: max(0, recorder.seconds - 1), gear: gear))
    }

    /// What your draft saves in watts at your speed, for the group card's badge.
    var draftWatts: Double { physics.draftSaving(speed: speed, draft: draft) }

    /// One virtual gear harder or easier, felt at once.
    func shift(up: Bool) {
        guard canShift else { return }
        let before = gears.gear
        gears.shift(by: up ? 1 : -1)
        guard gears.gear != before else { return }
        pushTrainer()
        onShift(up)
    }
}
