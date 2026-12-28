#if os(macOS)
import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

@MainActor
struct RemoteTests {
    private final class Outbox { var messages: [String] = [] }

    private func hub(_ app: AppSession) -> (RemoteHub, Outbox) {
        let outbox = Outbox()
        let hub = RemoteHub(pages: [WorkoutPage(app: app), SwapPage(app: app)]) { outbox.messages.append($0) }
        return (hub, outbox)
    }

    @Test func helloSendsEveryPage() async {
        let (hub, outbox) = hub(AppSession.mock())
        await hub.receive("H")
        #expect(outbox.messages.first == "L|2")
        #expect(outbox.messages.contains { $0.hasPrefix("G|0|Workout|") })
        #expect(outbox.messages.contains { $0.hasPrefix("G|1|Swap|") })
    }

    @Test func edgeSkipsTheIntervalAndPausesErg() async throws {
        let app = AppSession.mock()
        app.startRide(template: WorkoutLibrary.templates(in: .threshold)[0])
        let ride = try #require(app.ride)
        ride.start()
        let (hub, _) = hub(app)
        await hub.receive("H")
        let first = ride.player.currentIndex
        await hub.receive("A|0|skip")
        #expect(ride.player.currentIndex != first)
        await hub.receive("A|0|erg")
        #expect(ride.player.isErgPaused)
        await hub.receive("A|0|up")
        #expect(abs(ride.player.intensity - 1.05) < 0.001)
        ride.discard()
    }

    @Test func edgeDrivesAWorkoutInZephyrRide() async throws {
        let app = AppSession.mock()
        let template = try #require(WorkoutLibrary.templates(in: .threshold).first)
        await app.rideWorkoutNow(template: template, session: nil)
        app.zephyrRide?.worldLoading(.ready)
        let ride = try #require(app.zephyrRide)
        let (hub, outbox) = hub(app)
        await hub.receive("H")
        #expect(outbox.messages.contains { $0.contains("Ready") })
        await hub.receive("A|0|start")
        #expect(ride.phase == .riding)
        let first = ride.player?.currentIndex
        await hub.receive("A|0|skip")
        #expect(ride.player?.currentIndex != first)
        await hub.receive("A|0|erg")
        #expect(ride.player?.isErgPaused == true)
        await hub.receive("A|0|down")
        #expect(abs((ride.player?.intensity ?? 0) - 0.95) < 0.001)
        await hub.receive("A|0|pause")
        #expect(ride.isPaused)
        ride.discard()
    }

    @Test func edgeShiftsVirtualGearsOnTheRoad() async throws {
        let app = AppSession.mock()
        app.startZephyrRide(route: try #require(RouteLibrary.route(id: "polder-loop")))
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        ride.start()
        let (hub, outbox) = hub(app)
        await hub.receive("H")
        #expect(!outbox.messages.contains { $0.contains("gear_up") }, "no gears with virtual shifting off")
        ride.setFeel(TrainerFeel(virtualShifting: true), keep: false)
        outbox.messages = []
        await hub.receive("H")
        #expect(outbox.messages.contains { $0.contains("|gear_down|Gear -|gear_up|Gear +|") })
        await hub.receive("A|0|gear_up")
        await hub.receive("A|0|gear_up")
        await hub.receive("A|0|gear_down")
        #expect(ride.gears.gear == VirtualGears.neutral + 1)
        ride.discard()
    }

    @Test func edgeSwapsTodaysRideForStrengthAndBack() async throws {
        let app = AppSession.mock()
        guard let ride = app.training.todaysSessions.first(where: { $0.kind.isRide && $0.status == .planned }) else { return }
        let (hub, _) = hub(app)
        await hub.receive("A|1|swap")
        #expect(app.training.session(id: ride.id)?.swap?.kind == .strength)
        await hub.receive("A|1|undo")
        #expect(app.training.session(id: ride.id)?.swap == nil)
    }
}
#endif
