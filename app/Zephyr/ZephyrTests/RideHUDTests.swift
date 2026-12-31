import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// The HUD over the world: the top strip, the workout bar, the group's kits and thumbs-up, the graph's toggle and the
/// moments.
@MainActor
struct RideHUDTests {
    @Test func theStripLeadsWithPowerThenTheRideAndItsTotals() {
        let numbers = RideStripNumbers(power: 260, ftp: 260, weightKg: 65,
                                       now: RideAverages(power: 260, heartRate: 151, cadence: 91, speed: 34.24), averages: nil,
                                       gear: 14, distanceKm: 18.44, seconds: 2124)
        #expect(numbers.power == 260 && numbers.zoneFraction == 1 && numbers.wattsPerKg == 4)
        #expect(numbers.live.map(\.label) == ["Heart rate", "Cadence", "Speed", "Gear"])
        #expect(numbers.live.map(\.value) == ["151", "91", "34.2", "14"])
        #expect(numbers.totals.map(\.label) == ["Time", "Distance"] && numbers.totals.map(\.value) == ["35:24", "18.4"])
        #expect(numbers.powerAverage == nil && numbers.live.allSatisfy { $0.average == nil })
        let simple = RideStripNumbers(power: nil, ftp: 260, weightKg: 65, now: RideAverages(power: nil, heartRate: nil, cadence: nil, speed: 0),
                                      averages: RideAverages(power: 212, heartRate: 142, cadence: 88, speed: 31.6), gear: nil,
                                      distanceKm: 0, seconds: 0)
        #expect(simple.zoneFraction == nil && simple.live.first?.value == "–" && simple.live.count == 3)
        #expect(simple.powerAverage == "212" && simple.live.map(\.average) == ["142", "88", "31.6"])
    }

    @Test func theWorkoutBarShowsTheBlocksComingInTheNextTwentyMinutes() {
        func block(_ index: Int, _ start: Int, _ duration: Int) -> ResolvedInterval {
            ResolvedInterval(index: index, startSec: start, durationSec: duration, kind: .steady, lowWatts: 200, highWatts: 200,
                             cadence: nil, allOut: false)
        }
        let blocks = [block(0, 0, 600), block(1, 600, 300), block(2, 900, 300), block(3, 1200, 600), block(4, 1800, 900),
                      block(5, 2700, 60)]
        #expect(WorkoutBarBlocks.window(blocks, position: 0).map(\.index) == [0, 1, 2], "one starting at 20:00 waits")
        #expect(WorkoutBarBlocks.window(blocks, position: 650).map(\.index) == [1, 2, 3, 4])
        #expect(WorkoutBarBlocks.window(blocks, position: 1900).map(\.index) == [4, 5], "only what's left at the end")
        let long = [block(0, 0, 3600), block(1, 3600, 600), block(2, 4200, 600), block(3, 4800, 600)]
        #expect(WorkoutBarBlocks.window(long, position: 10).map(\.index) == [0, 1, 2], "at least three blocks")
        #expect(WorkoutBarBlocks.window(blocks, position: 2760).isEmpty)
    }

    @Test func complianceIsAColourAndAWayToGo() {
        #expect(WorkoutBarCompliance(average: 250, asked: 250) == .onTarget)
        #expect(WorkoutBarCompliance(average: 226, asked: 250) == .onTarget)
        #expect(WorkoutBarCompliance(average: 200, asked: 250) == .under)
        #expect(WorkoutBarCompliance(average: 290, asked: 250) == .over)
        #expect(WorkoutBarCompliance(average: nil, asked: 250) == nil && WorkoutBarCompliance(average: 200, asked: nil) == nil)
        #expect(WorkoutBarCompliance.under.symbol == "arrow.up" && WorkoutBarCompliance.over.symbol == "arrow.down")
        #expect(WorkoutBarCompliance.onTarget.color == Theme.success && WorkoutBarCompliance.under.color == Theme.warning)
        #expect(WorkoutBarCompliance.over.spoken == "ease off a little")
    }

    @Test func kitDotsMatchTheWorldsSlotsAndPacersWearTheirOwn() {
        #expect(RiderKits.jersey(slot: 0) == Theme.World.kit(RiderLook.worldKit(0).jersey))
        #expect(RiderKits.jersey(slot: 7) == Theme.World.kit(RiderLook.worldKit(7).jersey))
        let firstPacer = RiderKits.bots - RiderKits.pacers
        #expect(RiderKits.jersey(slot: firstPacer) == Theme.World.kit(RiderLook.pacerPaints[0]))
        #expect(RiderKits.jersey(slot: RiderKits.bots - 1) == Theme.World.kit(RiderLook.pacerPaints[5]))
    }

    @Test func aThumbsUpGoesToAnyWorldRiderInOneClick() async throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        let pacer = try #require(app.pacers().first { $0.matches("Marit") })
        await app.rideWithPacer(pacer)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        trainer.simulate(power: pacer.wattsPerKg * app.training.profile.weightKg)
        ride.start()
        for _ in 1...(30 * 20) { ride.tick(dt: 0.05) }
        let other = try #require(ride.standings.first { standing in !standing.isYou && ride.riders.contains { $0?.id == standing.id } })
        #expect(ride.canGiveThumbsUp)
        #expect(ride.kitColours[other.id] != nil)
        if let you = ride.standings.first(where: \.isYou) {
            #expect(ride.kitColours[you.id] == Theme.World.kit(app.training.profile.riderLook.jersey))
        }
        ride.thumbsUp(to: other.id)
        for _ in 1...20 { ride.tick(dt: 0.05) }
        #expect(ride.announcement?.kind == .thumbsUp && ride.announcement?.message.contains(other.name) == true)
    }

    @Test func theGraphWaitsForItsToggleAndItsData() {
        #expect(!RideWorldHUD<EmptyView>.showsGraph(toggle: false, seconds: 600))
        #expect(!RideWorldHUD<EmptyView>.showsGraph(toggle: true, seconds: 2))
        #expect(RideWorldHUD<EmptyView>.showsGraph(toggle: true, seconds: 5))
    }

    @Test func aClimbBannerShowsOnlyAtItsFootWithItsName() throws {
        let route = try #require(EngineRoutes.all.first { !$0.climbs.isEmpty && $0.climbs[0].startM > 500 })
        let climb = route.climbs[0]
        let named = route.segments.first { $0.segment.kind == .climb && $0.startM < climb.endM && $0.endM > climb.startM - 300 }
        let foot = min(climb.startM, named?.startM ?? climb.startM)
        let moment = try #require(ClimbMoment.at(route: route, distance: foot + 50, ridden: foot + 50))
        #expect(moment.startM == foot && moment.lengthM == climb.lengthM && moment.name == (named?.segment.name ?? "Climb"))
        #expect(moment.figures.hasSuffix("%") && moment.figures.contains(" · "))
        #expect(ClimbMoment.at(route: route, distance: foot + 250, ridden: 2000) == nil, "past its foot")
        #expect(ClimbMoment.at(route: route, distance: foot - 50, ridden: 2000) == nil, "not yet on it")
        #expect(ClimbMoment.at(route: route, distance: foot + 50, ridden: 10) == nil, "started part way up")
    }

    @Test func theRaceCountdownCountsTheLastFiveSecondsThenGo() {
        #expect(RaceCountdown.label(penSeconds: 12) == nil)
        #expect(RaceCountdown.label(penSeconds: 5) == "5")
        #expect(RaceCountdown.label(penSeconds: 4.2) == "5")
        #expect(RaceCountdown.label(penSeconds: 0.3) == "1")
        #expect(RaceCountdown.label(penSeconds: 0) == nil && RaceCountdown.label(penSeconds: nil) == nil)
        #expect(RaceCountdown.goSeconds == 1.5)
    }
}
