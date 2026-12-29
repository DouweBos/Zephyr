import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// Hardware shifters in a ride: a button's bound action reaches the ride, gears only shift while virtual gears set the
/// trainer in SIM, and the rider's bindings are kept.
@MainActor
struct ShifterRideTests {
    private func ride(seconds: Int, _ ride: ZephyrRideSession, from clock: inout Date) {
        for _ in 0..<(seconds * 10) {
            clock = clock.addingTimeInterval(0.1)
            ride.tick(dt: 0.1, now: clock)
        }
    }

    private func start(_ app: AppSession) throws -> ZephyrRideSession {
        let trainer = try #require(app.trainer as? MockTrainer)
        app.startZephyrRide(route: try #require(RouteLibrary.route(id: "polder-loop")))
        let ride = try #require(app.zephyrRide)
        ride.setFeel(TrainerFeel(virtualShifting: true), keep: false)
        ride.worldLoading(.ready)
        trainer.simulate(power: 200)
        ride.start()
        return ride
    }

    @Test func shifterButtonsShiftInSimAndMarkLaps() throws {
        let app = AppSession.mock()
        let ride = try start(app)
        var clock = Date.now
        self.ride(seconds: 5, ride, from: &clock)
        app.shifters.press(.rightShoulder)
        app.shifters.press(.rightShoulder)
        app.shifters.press(.dpadDown)
        #expect(ride.gears.gear == VirtualGears.neutral + 1)
        app.shifters.press(.dpadLeft)
        #expect(ride.gears.gear == VirtualGears.neutral + 1, "an unbound button does nothing")
        let camera = ride.camera
        app.shifters.press(.x)
        #expect(ride.camera == camera.next, "X changes the camera")
        ride.setCamera(camera)
        self.ride(seconds: 5, ride, from: &clock)
        app.shifters.press(.a)
        #expect(ride.lapMarks.count == 1)
        // In ERG the workout sets the power: the gear stays.
        app.startWorkoutInRide(try #require(WorkoutLibrary.template(id: "vo2-5x4")))
        self.ride(seconds: 2, ride, from: &clock)
        app.shifters.press(.rightShoulder)
        #expect(ride.gears.gear == VirtualGears.neutral + 1 && !ride.canShift)
    }

    @Test func theScriptPressesAShifterButton() {
        var script = RideScript("10 press rightShoulder; 20 press a; 30 press nothing")
        #expect(script.due(at: 30) == [.press(.rightShoulder), .press(.a)])
    }

    @Test func bindingsAreKeptBetweenLaunches() throws {
        let defaults = try #require(UserDefaults(suiteName: "ShifterRideTests"))
        defaults.removePersistentDomain(forName: "ShifterRideTests")
        let shifters = HardwareShifters(defaults: defaults)
        #expect(shifters.bindings == .standard)
        shifters.bind(.lap, to: .x)
        #expect(HardwareShifters(defaults: defaults).bindings.action(for: .x) == .lap)
        var pressed: [ShifterAction] = []
        shifters.perform = { pressed.append($0) }
        shifters.press(.x)
        shifters.press(.a)
        #expect(pressed == [.lap], "A let go of the lap")
        shifters.resetBindings()
        #expect(HardwareShifters(defaults: defaults).bindings == .standard)
        defaults.removePersistentDomain(forName: "ShifterRideTests")
    }
}
