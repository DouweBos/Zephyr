// Ride/ZephyrRideSession+Workouts.swift
// Zephyr
//
// Switching mid-ride: a workout started part-way through a free ride, a workout dropped back to free riding, and laps.
// The trainer eases across either way; the ride records both parts and the plan counts the workout's.

import Foundation
import ZephyrKit

/// The workout a ride was ridden for: which, for which planned session, and the ride seconds it covered.
struct WorkoutPart: Equatable {
    let template: WorkoutTemplate
    let session: PlannedSession?
    let startSec: Int
    var endSec: Int?
}

extension ZephyrRideSession {
    /// A workout is on and not yet done.
    var isRidingWorkout: Bool { player.map { !$0.isFinished } ?? false }

    /// Starts `template` from here, in ERG, easing the trainer from the road onto its first target. The workout counts
    /// as `session` in the plan; any workout before it stops counting.
    func startWorkout(_ template: WorkoutTemplate, session: PlannedSession? = nil) {
        guard phase != .finished, !isRidingWorkout else { return }
        let template = profile.asRidden(template)
        let at = recorder.seconds
        if phase == .riding, at > 0 { lapMarks.append(at) }
        handOver()
        self.template = template
        workoutPart = WorkoutPart(template: template, session: session, startSec: at)
        // Laid along a named route from here so the minimap and profile show its efforts; a free ride's road isn't there yet.
        workout = freeRide == nil
            ? RouteWorkout(steps: template.steps(for: .indoor), ftp: ftp, physics: physics, route: route, startM: distance) : nil
        player = WorkoutPlayer(template: template, ftp: ftp, variant: .indoor)
        tracker = ComplianceTracker()
        compliance = nil
        group.ridesYourWorkout = group.pacePartner == nil
        cue(.intervalChange)
        pushTrainer()
    }

    /// Back to riding the road: the workout so far is kept as the session's part, the trainer eases onto the gradient.
    func dropWorkout() {
        guard isRidingWorkout else { return }
        let at = recorder.seconds
        if at > 0 { lapMarks.append(at) }
        handOver()
        workoutPart?.endSec = at
        player = nil
        template = nil
        workout = nil
        group.ridesYourWorkout = false
        pushTrainer()
    }

    /// A new lap from now, as a head unit's lap button: it shows in the saved ride's laps.
    func markLap() {
        guard phase == .riding, recorder.seconds > 0, lapMarks.last != recorder.seconds else { return }
        lapMarks.append(recorder.seconds)
    }

    /// Laps pressed or made by switching, counting the one under way.
    var lapCount: Int { lapMarks.count + 1 }
}
