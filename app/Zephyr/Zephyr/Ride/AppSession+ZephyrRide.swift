// Ride/AppSession+ZephyrRide.swift
// Zephyr
//
// Starting and ending Zephyr Ride from anywhere: a route on its own, or a workout matched to one.

import Foundation
import ZephyrKit

extension AppSession {
    /// From a workout's detail or today's session: Zephyr Ride opens with that workout waiting to be matched.
    func openZephyrRide(template: WorkoutTemplate, session: PlannedSession? = nil) {
        zephyrRideWorkout = (template, session)
        select(.zephyrRide)
    }

    func clearZephyrRideWorkout() { zephyrRideWorkout = nil }

    func startZephyrRide(route: Route, workout: RouteWorkout? = nil) {
        let pending = zephyrRideWorkout
        let ride = ZephyrRideSession(route: route, freeRide: route.id == FreeRide.routeID ? Self.freeRideStart : nil,
                                     workout: workout, template: workout == nil ? nil : pending?.template,
                                     session: workout == nil ? nil : pending?.session, ftp: training.ftp,
                                     profile: training.profile, trainer: trainer)
        ride.onFinish = { [weak self] activity in self?.finishRide(activity) }
        zephyrRide = ride
    }

    func closeZephyrRide() {
        if zephyrRide?.phase == .riding { zephyrRide?.discard() }
        zephyrRide = nil
        zephyrRideWorkout = nil
    }

    /// `-ZephyrRoute`: straight onto the road, with the mock trainer pedalling when running on fixtures.
    func launchRide(on route: Route) {
        select(.zephyrRide)
        startZephyrRide(route: route)
        guard isMock, let mock = trainer as? MockTrainer else { return }
        mock.connect(MockTrainer.kickr)
        zephyrRide?.start()
    }

    /// Free rides start in Market Square, heading out on Beech Road towards the hills.
    static var freeRideStart: FreeRide {
        let world = WorldMap.aeolia
        let road = world.roads.first { $0.name == "Beech Road" } ?? world.roads[0]
        return FreeRide(start: Traversal(road: road.id, forward: road.from == "market"))
    }

    /// The rider and bike for route estimates: the profile's weight.
    var ridePhysics: RidePhysics { RidePhysics(riderKg: training.profile.weightKg) }
}
