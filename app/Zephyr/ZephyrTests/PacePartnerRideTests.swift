import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// Pace partners in Zephyr Ride, and the kit the world dresses them in.
@MainActor
struct PacePartnerRideTests {
    private func steadySession(_ app: AppSession) throws -> WorkoutTemplate {
        let ftp = app.training.ftp, kg = app.training.profile.weightKg
        return try #require(WorkoutLibrary.templates(in: .endurance).first { PacePartner.forWorkout($0, ftp: ftp, kg: kg) != nil })
    }

    @Test func aSteadySessionOnAPacePartnerRidesTheRoadOnTheirWheel() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        let route = try #require(EngineRoutes.route(id: "polder-loop"))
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
        for _ in 1...1200 { ride.tick(dt: 0.05) }
        #expect(!ride.isErg)
        #expect(trainer.target == nil && trainer.grade != nil)
        #expect(ride.partner?.name == partner.name && ride.partnerRider != nil)
        #expect(ride.standings.contains { $0.isPacePartner })
    }

    @Test func aZonePartnerRidesARouteAndNotAWorkout() throws {
        let app = AppSession.mock()
        let route = try #require(EngineRoutes.route(id: "polder-loop"))
        let partners = app.pacePartners(for: nil)
        #expect(partners.map(\.pace) == PacePartner.Pace.allCases)
        app.choosePacePartner(partners[1])
        app.startZephyrRide(route: route)
        #expect(app.zephyrRide?.partner?.name == partners[1].name)
        let template = try #require(WorkoutLibrary.templates(in: .threshold).first)
        #expect(app.pacePartners(for: template).isEmpty)
        let matched = RouteWorkout(steps: template.steps(for: .indoor), ftp: app.training.ftp, physics: app.ridePhysics,
                                   route: route, startM: 0)
        app.startZephyrRide(route: route, workout: matched, template: template)
        #expect(app.zephyrRide?.partner == nil && app.zephyrRide?.partnerRider == nil)
    }

    @Test func thePartnerChangesMidRideAndWearsTheirPacesKit() throws {
        let app = AppSession.mock()
        let route = try #require(EngineRoutes.route(id: "polder-loop"))
        app.choosePacePartner(app.pacePartners(for: nil)[1])
        app.startZephyrRide(route: route)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        ride.start()
        #expect(ride.partnerRider?.pace == .endurance)
        #expect(ride.canChangePartner)
        ride.changePartner(to: .tempo)
        #expect(ride.partner?.name == ride.partnersOnOffer.first { $0.pace == .tempo }?.name)
        #expect(ride.remoteStatus.partner?.name == ride.partner?.name)
        // Zephyr World dresses the new partner in their pace's kit.
        #expect(ride.partnerRider?.pace == .tempo)
        let kits = RiderKits.all(look: RiderLook(), partner: ride.partnerRider)
        #expect(kits.contains("\"look\""))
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
        app.startZephyrRide(route: try #require(EngineRoutes.route(id: "polder-loop")))
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        ride.start()
        #expect(ride.partner == nil)
        ride.changePartner(to: .recovery)
        #expect(ride.partner?.pace == .recovery)
        #expect(ride.standings.contains { $0.isPacePartner })
    }
}
