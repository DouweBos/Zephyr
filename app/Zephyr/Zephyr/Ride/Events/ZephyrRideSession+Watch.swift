// Ride/Events/ZephyrRideSession+Watch.swift
// Zephyr
//
// Watching the rest of a race after your line: the camera follows the leader, a rival, the next to finish or a rider
// picked from the live results, while your trainer spins easy and your recording stays as it was at the line.

import Foundation
import ZephyrKit

extension ZephyrRideSession {
    /// The trainer while you watch: a flat road with no draft or road feel, an easy spin whatever the field rides.
    static let watchingResistance = TrainerDirector.Control.road(grade: 0, crr: RoadSurface.asphalt.crr, draft: 0)

    /// Watching now; the watch is kept once the ride ends, so the activity is still cut at the line.
    var isWatching: Bool { watch != nil && phase == .riding }

    /// Over a race's line with riders still on the road to it.
    var canWatch: Bool { phase == .riding && isRace && eventFinishedSec != nil && watch == nil && !group.raceIsOver }

    /// The rider the world's camera follows, when it isn't you.
    var watchedRiderID: Int? { watch?.riderID }

    /// The camera Zephyr World draws: the rider's eye is yours alone, so watching another rider it's the chase.
    var worldCamera: RideCamera { isWatching && camera == .firstPerson ? .chase : camera }

    /// Starts watching (or follows another target while watching): the recording goes back to the line and stops there,
    /// the trainer eases to a flat spin and the ride's checkpoint is the ride to the line.
    func watchRace(_ target: WatchTarget = .leader) {
        if var watch {
            watch.follow(target, in: group)
            self.watch = watch
        } else {
            guard canWatch else { return }
            watchSeconds = recorder.seconds
            if let atFinish {
                recorder = atFinish.recorder
                lapMarks = atFinish.lapMarks
                gearChanges = atFinish.gearChanges
                onCheckpoint(atFinish)
            }
            handover = nil
            setCleanView(false)
            watch = RaceWatch(target, in: group)
            pushTrainer()
        }
        refreshWatch()
    }

    /// The rider ahead of (or behind) the one watched, still racing.
    func watchStep(ahead: Bool) {
        guard var watch else { return }
        watch.step(ahead: ahead, in: group)
        self.watch = watch
        refreshWatch()
    }

    /// Leaves the race (Done, Esc, the last rider in): the ride ends at your line and its summary shows.
    func stopWatching() {
        guard isWatching else { return }
        finish()
    }

    /// Once a second while watching: who's followed, the live results, the trainer kept easy; nothing is recorded.
    func watchSecond() {
        watchSeconds += 1
        guard var watch else { return }
        watch.update(in: group)
        self.watch = watch
        racePosition = group.racePosition()
        refreshWatch()
        pushTrainer()
        if watch.isDone(in: group) { finish() }
    }

    private func refreshWatch() {
        group.focus(on: watch?.riderID)
        watchStatus = watch?.status(in: group)
    }

    /// What the ride looked like at the line, kept so watching on records nothing past it.
    func keepFinish() {
        guard isRace, atFinish == nil else { return }
        atFinish = checkpoint()
    }

    /// The ride's clock for scripts: on past the line while watching, though the recording stopped there.
    var scriptSecond: Int { watch != nil ? watchSeconds : recorder.seconds }
}
