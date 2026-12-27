import Foundation
import RealityKit
import Testing
import ZephyrKit
@testable import Zephyr

/// Pace partners in Zephyr Ride, and the riders the world draws as the group comes and goes.
@MainActor
struct PacePartnerRideTests {
    private func steadySession(_ app: AppSession) throws -> WorkoutTemplate {
        let ftp = app.training.ftp, kg = app.training.profile.weightKg
        return try #require(WorkoutLibrary.templates(in: .endurance).first { PacePartner.forWorkout($0, ftp: ftp, kg: kg) != nil })
    }

    @Test func aSteadySessionOnAPacePartnerRidesTheRoadOnTheirWheel() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        let route = try #require(RouteLibrary.route(id: "polder-loop"))
        let template = try steadySession(app)
        let partner = try #require(app.pacePartners(for: template).first)
        app.choosePacePartner(partner)
        app.openZephyrRide(template: template)
        let matched = RouteWorkout(steps: template.steps(for: .indoor), ftp: app.training.ftp, physics: app.ridePhysics,
                                   route: route, startM: 0)
        app.startZephyrRide(route: route, workout: matched)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        trainer.simulate(power: partner.wattsPerKg * app.training.profile.weightKg)
        ride.start()
        let start = Date.now
        for k in 1...1200 { ride.tick(dt: 0.05, now: start.addingTimeInterval(Double(k) * 0.05)) }
        #expect(!ride.isErg)
        #expect(trainer.target == nil && trainer.grade != nil)
        #expect(ride.group.pacePartner?.name == partner.name)
        #expect(!ride.group.ridesYourWorkout)
        #expect(ride.partner?.name == partner.name)
        #expect(ride.standings.contains { $0.isPacePartner })
    }

    @Test func aZonePartnerRidesARouteAndNotAWorkout() throws {
        let app = AppSession.mock()
        let route = try #require(RouteLibrary.route(id: "polder-loop"))
        let partners = app.pacePartners(for: nil)
        #expect(partners.map(\.pace) == PacePartner.Pace.allCases)
        app.choosePacePartner(partners[1])
        app.startZephyrRide(route: route)
        #expect(app.zephyrRide?.group.pacePartner?.name == partners[1].name)
        let template = try #require(WorkoutLibrary.templates(in: .threshold).first)
        #expect(app.pacePartners(for: template).isEmpty)
        let matched = RouteWorkout(steps: template.steps(for: .indoor), ftp: app.training.ftp, physics: app.ridePhysics,
                                   route: route, startM: 0)
        app.startZephyrRide(route: route, workout: matched, template: template)
        #expect(app.zephyrRide?.group.pacePartner == nil)
        #expect(app.zephyrRide?.group.ridesYourWorkout == true)
    }

    @Test func ridersOffTheRoadAreHiddenInBothWorlds() throws {
        let route = try #require(RouteLibrary.route(id: "polder-loop"))
        let group = GroupRide(seed: 3, yourKg: 72, yourFTP: 250, at: 3000)
        #expect(group.bots.contains { !$0.isOnRoad })
        let scene = WorldScene()
        scene.update(route: route, distance: 3000, cadence: 85, speed: 8, group: group, dt: 1)
        #expect(scene.pack.riders.count == GroupRide.maxBots)
        for (k, rider) in scene.pack.riders.enumerated() {
            let onRoad = k < group.bots.count && Array(group.bots)[k].isOnRoad
            #expect(rider.avatar.root.isEnabled == onRoad)
            // Zephyr World draws every rider it's sent, so those off the road go far under the ground.
            #expect((rider.avatar.root.position(relativeTo: nil).y < -1000) == !onRoad)
        }
    }

    @Test func thePartnerChangesMidRideAndWearsTheirPacesKitInBothWorlds() throws {
        let app = AppSession.mock()
        let route = try #require(RouteLibrary.route(id: "polder-loop"))
        app.choosePacePartner(app.pacePartners(for: nil)[1])
        app.startZephyrRide(route: route)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        ride.start()
        let scene = WorldScene()
        scene.update(route: route, distance: ride.distance, cadence: 85, speed: 8, group: ride.group, dt: 0.1)
        let slot = try #require(ride.group.pacePartner).id - 1
        #expect(scene.pack.riders[slot].avatar.look == .pacePartner(.endurance))
        let dressed = scene.pack.revision
        #expect(ride.canChangePartner)
        ride.changePartner(to: .tempo)
        #expect(ride.partner?.name == ride.partnersOnOffer.first { $0.pace == .tempo }?.name)
        #expect(ride.remoteStatus.partner?.name == ride.partner?.name)
        scene.update(route: route, distance: ride.distance, cadence: 85, speed: 8, group: ride.group, dt: 0.1)
        #expect(scene.pack.riders[slot].avatar.look == .pacePartner(.tempo))
        // Zephyr World is sent the re-dressed riders.
        #expect(scene.pack.revision == dressed + 1)
        // Riding a steady session on its target partner, the partner stays.
        let template = try steadySession(app)
        app.choosePacePartner(try #require(app.pacePartners(for: template).first))
        app.openZephyrRide(template: template)
        app.startZephyrRide(route: route, workout: RouteWorkout(steps: template.steps(for: .indoor), ftp: app.training.ftp,
                                                                  physics: app.ridePhysics, route: route, startM: 0))
        #expect(app.zephyrRide?.canChangePartner == false)
    }

    @Test func theGroupAloneTakesOnAPartnerMidRide() throws {
        let app = AppSession.mock()
        app.choosePacePartner(nil)
        app.startZephyrRide(route: try #require(RouteLibrary.route(id: "polder-loop")))
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        ride.start()
        #expect(ride.partner == nil)
        ride.changePartner(to: .recovery)
        #expect(ride.group.pacePartner?.partnerPace == .recovery)
        #expect(ride.standings.contains { $0.isPacePartner })
    }
}
