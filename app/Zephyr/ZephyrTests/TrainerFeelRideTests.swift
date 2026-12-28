import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// The trainer feel in a ride: it shapes only the grade the trainer hears in SIM. The world, the recording, ERG and the
/// load are the same whatever it's set to.
@MainActor
struct TrainerFeelRideTests {
    private func ride(seconds: Int, _ ride: ZephyrRideSession, from clock: inout Date) {
        for _ in 0..<(seconds * 10) {
            clock = clock.addingTimeInterval(0.1)
            ride.tick(dt: 0.1, now: clock)
        }
    }

    private func start(_ routeID: String, feel: TrainerFeel, watts: Double, app: AppSession? = nil) throws -> (ZephyrRideSession, MockTrainer) {
        let app = app ?? AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        app.startZephyrRide(route: try #require(RouteLibrary.route(id: routeID)))
        let ride = try #require(app.zephyrRide)
        ride.setFeel(feel, keep: false)
        ride.worldLoading(.ready)
        trainer.simulate(power: watts)
        ride.start()
        return (ride, trainer)
    }

    @Test func theFeelNeverChangesTheWorldTheRecordingOrTheLoad() throws {
        let feels = [
            TrainerFeel.standard, TrainerFeel(difficulty: 1, descentShare: 1), TrainerFeel(difficulty: 0, descentShare: 0),
            TrainerFeel(steadyClimb: true), TrainerFeel(virtualShifting: true)
        ]
        var outcomes: [[Double]] = [], grades: [[Double]] = []
        for feel in feels {
            let (ride, trainer) = try start("beech-hills", feel: feel, watts: 230)
            for _ in 0..<6 { ride.shift(up: true) }
            var clock = Date.now, heard: [Double] = []
            for _ in 0..<480 {
                self.ride(seconds: 1, ride, from: &clock)
                heard.append(trainer.grade ?? 0)
            }
            ride.finish()
            let activity = try #require(ride.savedActivity)
            outcomes.append([ride.distance, ride.climbed, ride.speed, activity.tss ?? -1, activity.normalizedPower ?? -1,
                             activity.elevationM ?? -1] + (activity.streams?.altitude ?? []))
            grades.append(heard)
        }
        #expect(Set(outcomes).count == 1, "distance, speed, climbing, altitude and load are identical for every feel")
        #expect(Set(grades).count == feels.count, "while the trainer felt each one differently")
    }

    @Test func ergIgnoresEveryFeelAndTheGear() throws {
        let app = AppSession.mock()
        let (ride, trainer) = try start("beech-hills", feel: .standard, watts: 200, app: app)
        var clock = Date.now
        app.startWorkoutInRide(try #require(WorkoutLibrary.template(id: "vo2-5x4")))
        self.ride(seconds: 10, ride, from: &clock)
        let target = trainer.target, sims = trainer.simulationWrites, drafts = trainer.draftWrites
        #expect(target != nil && ride.isErg)
        ride.setFeel(TrainerFeel(difficulty: 1, descentShare: 1, steadyClimb: true, virtualShifting: true), keep: false)
        #expect(!ride.canShift && ride.shownGear == nil, "no gears while ERG holds the target")
        ride.shift(up: true)
        #expect(ride.gears.gear == VirtualGears.neutral)
        self.ride(seconds: 20, ride, from: &clock)
        #expect(trainer.target == ride.player?.ergWatts)
        #expect(trainer.simulationWrites == sims && trainer.draftWrites == drafts, "no grade, Crr or draft reaches ERG")
        // Off ERG the gear is offered and shifts the road.
        ride.toggleErg()
        #expect(ride.canShift && ride.shownGear == VirtualGears.neutral)
    }

    @Test func aHarderGearFeelsSteeperOnlyInSim() throws {
        let (ride, trainer) = try start("polder-loop", feel: TrainerFeel(virtualShifting: true), watts: 200)
        var clock = Date.now
        self.ride(seconds: 5, ride, from: &clock)
        let neutral = try #require(trainer.grade)
        #expect(abs(neutral - ride.feel.feltGrade(ride.feel.roadGrade(on: ride.route, at: ride.distance))) < 0.003)
        for _ in 0..<6 { ride.shift(up: true) }
        #expect(ride.gears.gear == 18)
        #expect((trainer.grade ?? 0) > neutral + 0.02, "the shift is felt at once")
        for _ in 0..<12 { ride.shift(up: false) }
        #expect((trainer.grade ?? 0) < neutral)
    }

    @Test func theGearsRiddenGoInTheSavedRideAndItsFIT() throws {
        let (ride, _) = try start("polder-loop", feel: TrainerFeel(virtualShifting: true), watts: 200)
        var clock = Date.now
        self.ride(seconds: 30, ride, from: &clock)
        ride.shift(up: true)
        ride.shift(up: true)
        self.ride(seconds: 40, ride, from: &clock)
        ride.shift(up: false)
        self.ride(seconds: 30, ride, from: &clock)
        ride.finish()
        let activity = try #require(ride.savedActivity)
        #expect(activity.gearChanges?.map(\.gear) == [12, 14, 13])
        #expect(activity.gearChanges?.first?.second == 0)
        #expect(activity.gearChanges?.map(\.second) == [0, 30, 70])
        #expect(!FITEncoder.encode(activity).isEmpty)
    }

    @Test func theScriptChangesTheFeelForThisRideOnly() {
        var script = RideScript("10 shift up; 20 shift down; 30 difficulty 75; 40 shift sideways")
        #expect(script.due(at: 30) == [.shift(up: true), .shift(up: false), .difficulty(0.75)])
        #expect(script.due(at: 100).isEmpty, "an unknown shift is dropped")
        let rest = RideScript("descents 0; steady on; gears off").steps.map(\.action)
        #expect(rest == [.descents(0), .steady(true), .gears(false)])
    }
}
