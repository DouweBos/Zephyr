import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// Starting Zephyr Ride with one of the ladder's pacers.
@MainActor
struct PacerStartTests {
    @Test func theLadderComesFromTheEngineWithYourZones() {
        let app = AppSession.mock()
        let pacers = app.pacers()
        #expect(pacers.map(\.wattsPerKg) == [1.5, 2.2, 2.8, 3.3, 3.8, 4.3])
        #expect(pacers.allSatisfy { EngineRoutes.route(id: $0.routeID) != nil && !$0.zone.isEmpty && !$0.suggested })
        #expect(pacers.first { $0.matches("marit") }?.id == 902 && pacers.first { $0.matches("2.8") }?.id == 902)
    }

    @Test func aPacerStartRidesTheirRouteWithTheWorldsRiders() async throws {
        let app = AppSession.mock()
        let pacer = try #require(app.pacers().first { $0.matches("Marit") })
        await app.rideWithPacer(pacer)
        let ride = try #require(app.zephyrRide)
        #expect(ride.route.id == pacer.routeID && ride.pacer == pacer && ride.template == nil)
        let setup = ZephyrRideSession.setup(route: ride.route, startM: 0, ftp: 250, profile: app.training.profile, pacer: pacer,
                                            day: .now)
        #expect(setup["pacer"] as? Int == 902 && setup["worldRiders"] as? Bool == true)
    }

    @Test func aSteadySessionWithItsPacerRidesTheRoadWithErgOff() async throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        let ftp = app.training.ftp, kg = app.training.profile.weightKg
        let template = try #require(WorkoutLibrary.templates(in: .endurance).first { Pacer.steadyTarget($0, ftp: ftp, kg: kg) != nil })
        let pacer = try #require(app.pacer(for: template))
        #expect(pacer.suggested)
        let intervals = try #require(WorkoutLibrary.templates(in: .threshold).first)
        #expect(app.pacer(for: intervals) == nil, "an interval session gets no pacer")
        await app.rideWithPacer(pacer, template: template)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        trainer.simulate(power: pacer.wattsPerKg * kg)
        ride.start()
        for _ in 1...600 { ride.tick(dt: 0.05) }
        #expect(ride.isRidingWorkout && !ride.isErg)
        #expect(trainer.target == nil && trainer.grade != nil)
    }
}
