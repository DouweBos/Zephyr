// Ride/ZephyrRideSession+Workouts.swift
// Zephyr
//
// Switching mid-ride: a workout started part-way through a free ride, a workout dropped back to free riding, and laps.
// The engine eases the trainer across either way and records both parts; the plan counts the workout's.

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
    /// Starts `template` from here, in ERG, easing the trainer from the road onto its first target. The workout counts
    /// as `session` in the plan; any workout before it stops counting.
    func startWorkout(_ template: WorkoutTemplate, session: PlannedSession? = nil) {
        guard phase != .finished, !isRidingWorkout else { return }
        let template = profile.asRidden(template)
        self.template = template
        workoutPart = WorkoutPart(template: template, session: session, startSec: seconds)
        // Laid along a named route from here so the minimap and profile show its efforts; a free ride's road isn't there yet.
        workout = freeRide == nil
            ? RouteWorkout(steps: template.steps(for: .indoor), ftp: ftp, physics: RidePhysics(riderKg: profile.weightKg), route: route,
                           startM: distance) : nil
        compliance = nil
        command(["do": "startWorkout", "workout": Self.workout(template, session: session)])
        cue(.intervalChange)
    }

    /// Back to riding the road: the workout so far is kept as the session's part, the trainer eases onto the gradient.
    func dropWorkout() {
        guard isRidingWorkout else { return }
        workoutPart?.endSec = seconds
        template = nil
        workout = nil
        command(["do": "dropWorkout"])
    }

    /// A new lap from now, as a head unit's lap button: it shows in the saved ride's laps.
    func markLap() {
        guard phase == .riding else { return }
        command(["do": "lap"])
    }
}
