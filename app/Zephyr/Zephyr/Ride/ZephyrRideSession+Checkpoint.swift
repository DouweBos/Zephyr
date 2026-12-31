// Ride/ZephyrRideSession+Checkpoint.swift
// Zephyr
//
// The ride written down every 10 s from a minute in: the engine's checkpoint of it beside what only the app knows, and a
// ride rebuilt from one after a crash or quit.

import Foundation
import ZephyrKit

extension ZephyrRideSession {
    /// The engine's checkpoint (as it sent it, or as it stands now) with the app's part of the ride.
    func checkpoint(_ engine: [String: Any]? = nil, at date: Date = .now) -> RideCheckpoint {
        let json = engine.flatMap { try? JSONSerialization.data(withJSONObject: $0) }.map { String(decoding: $0, as: UTF8.self) }
            ?? self.engine.checkpoint()
        return RideCheckpoint(savedAt: date, name: event?.name ?? workoutPart?.template.name ?? route.name, routeID: route.id,
                              freeRide: freeRide?.traversals, ftp: ftp, template: workoutPart?.template,
                              workoutSession: workoutPart?.session, workoutStartM: workout?.startM,
                              usesPowerMeter: trainer.usesPowerMeter, devices: trainer.connectedDevices, pacer: pacer,
                              event: event, eventSession: eventSession, feel: feel, engine: json)
    }

    /// A ride rebuilt from its checkpoint, on its road with its workout and event, ready to resume or to save as ridden.
    static func resuming(_ checkpoint: RideCheckpoint, profile: AthleteProfile, trainer: any TrainerControlling,
                         history: SegmentHistory, world: WorldLoad, conditions: RideConditions? = nil,
                         bike: RideBike? = nil) -> ZephyrRideSession? {
        let freeRide = checkpoint.freeRide.flatMap { EngineFreeRide(traversals: $0) }
        let eventRoute = checkpoint.event.flatMap { EngineRoutes.route(id: $0.routeID) }
        guard let route = freeRide?.route ?? EngineRoutes.route(id: checkpoint.routeID) ?? eventRoute else { return nil }
        // Only a workout still under way is laid along the road again; one already dropped rides on free.
        let template = checkpoint.isRidingWorkout ? checkpoint.template : nil
        let workout = template.flatMap { template in
            checkpoint.workoutStartM.map {
                RouteWorkout(steps: template.steps(for: .indoor), ftp: checkpoint.ftp, physics: RidePhysics(riderKg: profile.weightKg),
                             route: route, startM: $0)
            }
        }
        let ride = ZephyrRideSession(route: route, freeRide: freeRide, workout: workout, template: checkpoint.template,
                                     session: checkpoint.workoutSession, startM: checkpoint.numbers?.startM, ftp: checkpoint.ftp,
                                     profile: profile, trainer: trainer, history: history, world: world, conditions: conditions,
                                     pacer: checkpoint.pacer, day: checkpoint.startDate, event: checkpoint.event,
                                     feel: checkpoint.feel, restore: checkpoint.engine, bike: bike)
        ride.eventSession = checkpoint.eventSession
        if !checkpoint.isRidingWorkout { ride.template = nil }
        return ride
    }
}
