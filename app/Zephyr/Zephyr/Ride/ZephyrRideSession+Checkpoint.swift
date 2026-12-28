// Ride/ZephyrRideSession+Checkpoint.swift
// Zephyr
//
// A ride written down as it goes and picked up again after the app closed: the recording, the workout at its step, the
// road, laps, gears, segments and the event, so a resumed ride saves as one ride with a pause.

import Foundation
import ZephyrKit

extension ZephyrRideSession {
    func checkpoint(at date: Date = .now) -> RideCheckpoint {
        RideCheckpoint(savedAt: date, name: event?.name ?? workoutPart?.template.name ?? route.name, routeID: route.id,
                       freeRide: freeRide?.traversals, startM: distance - ridden, distance: distance, climbed: climbed, ftp: ftp,
                       recorder: recorder, template: workoutPart?.template, workoutSession: workoutPart?.session,
                       workoutStartSec: workoutPart?.startSec, workoutEndSec: workoutPart?.endSec, workoutStartM: workout?.startM,
                       player: player, tracker: tracker, lapMarks: lapMarks, gears: gears, gearChanges: gearChanges, feel: feel,
                       usesPowerMeter: trainer.usesPowerMeter, devices: trainer.connectedDevices, efforts: segments.efforts,
                       partner: partnerChoice, event: event, eventSession: eventSession, eventLapsMarked: eventLapsMarked,
                       eventFinishedSec: eventFinishedSec, eventLeftSec: eventLeftSec, rivalIDs: rivalIDs.sorted(),
                       groupTime: group.time)
    }

    /// Back where the checkpoint left off: the workout at the same step with the same time left (in ERG if ERG held), the
    /// laps, gears and segment efforts so far, and the field come up round you. Nothing rides until `start()`.
    func restore(_ checkpoint: RideCheckpoint) {
        restoreRecording(checkpoint)
        if let template = checkpoint.template, let startSec = checkpoint.workoutStartSec {
            workoutPart = WorkoutPart(template: template, session: checkpoint.workoutSession, startSec: startSec,
                                      endSec: checkpoint.workoutEndSec)
        }
        player = checkpoint.player
        if player?.isPaused == true { player?.togglePause() }
        tracker = checkpoint.tracker
        lapMarks = checkpoint.lapMarks
        gears = checkpoint.gears
        gearChanges = checkpoint.gearChanges
        segments.restore(efforts: checkpoint.efforts)
        eventSession = checkpoint.eventSession
        eventLapsMarked = checkpoint.eventLapsMarked
        eventFinishedSec = checkpoint.eventFinishedSec
        eventLeftSec = checkpoint.eventLeftSec
        group.rejoin(at: checkpoint.distance, time: checkpoint.groupTime)
        for id in checkpoint.rivalIDs { group.toggleRival(id) }
        rivalIDs = group.rivalIDs
        standings = group.standings()
        partner = group.partnerStatus
    }
}

extension ZephyrRideSession {
    /// A ride rebuilt from its checkpoint, on its road with its workout and event, ready to resume or to save as ridden.
    static func resuming(_ checkpoint: RideCheckpoint, profile: AthleteProfile, trainer: any TrainerControlling,
                         history: SegmentHistory, world: WorldLoad, conditions: RideConditions? = nil) -> ZephyrRideSession? {
        let freeRide = checkpoint.freeRide.map { FreeRide(traversals: $0) }
        guard let route = freeRide?.route ?? RouteLibrary.route(id: checkpoint.routeID) ?? checkpoint.event?.route else { return nil }
        // Only a workout still under way is laid along the road again; one already dropped rides on free.
        let riding = checkpoint.player.map { !$0.isFinished } ?? false
        let template = riding ? checkpoint.template : nil
        let workout = template.flatMap { template in
            checkpoint.workoutStartM.map {
                RouteWorkout(steps: template.steps(for: .indoor), ftp: checkpoint.ftp, physics: RidePhysics(riderKg: profile.weightKg),
                             route: route, startM: $0)
            }
        }
        let ride = ZephyrRideSession(route: route, freeRide: freeRide, workout: workout, template: template,
                                     session: checkpoint.workoutSession, startM: checkpoint.startM, ftp: checkpoint.ftp,
                                     profile: profile, trainer: trainer, history: history, world: world, conditions: conditions,
                                     partner: checkpoint.partner, day: checkpoint.recorder.startDate, event: checkpoint.event,
                                     feel: checkpoint.feel)
        ride.restore(checkpoint)
        return ride
    }
}
