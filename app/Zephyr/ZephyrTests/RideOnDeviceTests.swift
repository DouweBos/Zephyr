import CoreGraphics
import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// Riding on an iPad or iPhone: the layout each device and shape gets, Numbers only, heat and battery, the touch bar,
/// and a device riding itself not being the companion. Run on the Mac, where these are plain values.
@MainActor
struct RideOnDeviceTests {
    private let pad = CGSize(width: 1376, height: 1032)
    private let phone = CGSize(width: 402, height: 874)

    @Test func theLayoutFollowsTheDeviceAndItsShape() throws {
        #expect(RideDeviceLayout.resolve(device: .mac, size: pad) == .mac)
        #expect(RideDeviceLayout.resolve(device: .pad, size: pad) == .stand)
        #expect(RideDeviceLayout.resolve(device: .pad, size: CGSize(width: pad.height, height: pad.width)) == .padPortrait)
        // Slide Over or a third of Split View rides as a phone does.
        #expect(RideDeviceLayout.resolve(device: .pad, size: CGSize(width: 375, height: 1000)) == .holder)
        #expect(RideDeviceLayout.resolve(device: .phone, size: phone) == .holder)
        #expect(RideDeviceLayout.resolve(device: .phone, size: CGSize(width: phone.height, height: phone.width)) == .holderLandscape)

        #expect(RideDeviceLayout.stand.floatsHUD)
        // A wide Stage Manager window too short for the stand's columns rides as a phone on its side.
        #expect(RideDeviceLayout.resolve(device: .pad, size: CGSize(width: 1000, height: 700)) == .holderLandscape)
        #expect(!RideDeviceLayout.holder.floatsHUD)
        let stand = RideDeviceLayout.stand.frames(in: pad, showsWorld: true)
        #expect(stand.world == CGRect(origin: .zero, size: pad) && stand.panel == nil)

        // The holder: numbers on top, the world under them, the bar at the foot, nothing overlapping.
        let holder = RideDeviceLayout.holder.frames(in: phone, showsWorld: true)
        let panel = try #require(holder.panel), world = try #require(holder.world), bar = try #require(holder.bar)
        #expect(panel.minY == 0 && panel.maxY == world.minY && world.maxY == bar.minY && bar.maxY == phone.height)
        // Upright iPad: the world on top.
        let portrait = RideDeviceLayout.padPortrait.frames(in: CGSize(width: 1032, height: 1376), showsWorld: true)
        let top = try #require(portrait.world), below = try #require(portrait.panel)
        #expect(top.minY == 0 && below.minY > 0)
        // On its side: the world left, the numbers and bar right.
        let side = CGSize(width: phone.height, height: phone.width)
        let landscape = RideDeviceLayout.holderLandscape.frames(in: side, showsWorld: true)
        let left = try #require(landscape.world)
        #expect(left.maxX == landscape.panel?.minX)
        #expect(landscape.bar?.maxX == side.width)
    }

    @Test func announcementsShowOverTheWorldOrTheNumbers() {
        for layout in [RideDeviceLayout.padPortrait, .holder, .holderLandscape] {
            let riding = layout.frames(in: phone, showsWorld: true)
            #expect(RideScreen.announcementsFrame(riding, showsWorld: true) == riding.world, "\(layout)")
            let flat = layout.frames(in: phone, showsWorld: false)
            #expect(RideScreen.announcementsFrame(flat, showsWorld: false) == flat.panel, "\(layout)")
        }
    }

    @Test func numbersOnlyTurnsTheWorldOff() throws {
        for layout in [RideDeviceLayout.stand, .padPortrait, .holder, .holderLandscape] {
            let frames = layout.frames(in: phone, showsWorld: false)
            #expect(frames.world == nil, "\(layout)")
            #expect(frames.panel?.width == phone.width && frames.bar != nil, "\(layout)")
        }
        // It stays chosen for the next ride, as Settings' Flat ride view.
        let defaults = try #require(UserDefaults(suiteName: "RideOnDeviceTests"))
        defer { defaults.removePersistentDomain(forName: "RideOnDeviceTests") }
        ZephyrPreferences.setRidesFlat(true, in: defaults)
        #expect(ZephyrPreferences.ridesFlat(in: defaults))
        #expect(!RideScreen.opensWorld(available: true, prefersFlat: true))
        #expect(RideScreen.opensWorld(available: true, prefersFlat: false))
    }

    @Test func heatAndLowPowerStepTheQualityDown() {
        #expect(RideQuality.tier(thermal: .nominal, lowPower: false) == .full)
        #expect(RideQuality.tier(thermal: .fair, lowPower: false) == .balanced)
        #expect(RideQuality.tier(thermal: .serious, lowPower: false) == .saver)
        #expect(RideQuality.tier(thermal: .critical, lowPower: false) == .saver)
        #expect(RideQuality.tier(thermal: .nominal, lowPower: true) == .saver)
        #expect(RideQuality.full.frameRate == 60 && RideQuality.balanced.frameRate == 60 && RideQuality.saver.frameRate == 30)
        // The engine's QualityTier numbering.
        #expect(RideQuality.full.rawValue == 0 && RideQuality.balanced.rawValue == 1 && RideQuality.saver.rawValue == 2)
        #expect(RideQuality.suggestsNumbersOnly(thermal: .critical) && !RideQuality.suggestsNumbersOnly(thermal: .serious))
    }

    @Test func aLowBatteryWarnsUntilPluggedIn() {
        #expect(RideBatteryWarning.warning(level: 0.5, charging: false) == .none)
        #expect(RideBatteryWarning.warning(level: 0.19, charging: false) == .low(percent: 19))
        #expect(RideBatteryWarning.warning(level: 0.08, charging: false) == .critical(percent: 8))
        #expect(RideBatteryWarning.warning(level: 0.08, charging: true) == .none)
        // The simulator and the Mac report -1 or nothing.
        #expect(RideBatteryWarning.warning(level: -1, charging: false) == .none)
        #expect(RideBatteryWarning.warning(level: nil, charging: false) == .none)
        #expect(RideBatteryWarning.low(percent: 19).message == "Battery 19%: plug in to finish the ride")
    }

    @Test func theDeviceRidingIsNotTheCompanion() throws {
        let app = AppSession.mock()
        app.device = .pad
        #expect(!app.ridesOnThisDevice)
        app.startZephyrRide(route: try #require(EngineRoutes.route(id: "polder-loop")))
        #expect(app.ridesOnThisDevice && !app.showsRideRemote && !app.offersRideRemote)
        // A Mac's ride appearing mid-ride doesn't open the companion over this one.
        app.companionRideChanged(to: "mac-ride")
        #expect(!app.showsRideRemote)
        app.zephyrRide?.discard()
        app.closeZephyrRide()
        #expect(!app.ridesOnThisDevice)
        app.companionRideChanged(to: "mac-ride-2")
        #expect(app.showsRideRemote)
    }

    @Test func theTouchBarsButtonsAreBigAndLabelled() async throws {
        #expect(RideTouchBar.buttonSize >= 64)
        let app = AppSession.mock()
        let template = try #require(WorkoutLibrary.templates(in: .threshold).first)
        await app.rideWorkoutNow(template: template, session: nil)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        ride.start()
        let full = RideTouchAction.shown(for: ride, compact: false)
        #expect(full == [.pause, .lap, .skip, .lowerTarget, .raiseTarget, .erg])
        // At a phone's width Lap and ERG/SIM go into More.
        #expect(RideTouchAction.shown(for: ride, compact: true) == [.pause, .skip, .lowerTarget, .raiseTarget])
        for action in RideTouchAction.allCases {
            #expect(!action.label(ride).isEmpty && !action.symbol(ride).isEmpty, "\(action)")
        }
        #expect(Set(RideTouchAction.allCases.map { $0.label(ride) }).count == RideTouchAction.allCases.count)
        ride.discard()
    }

    @Test func theTouchBarDrivesTheRide() async throws {
        let app = AppSession.mock()
        let template = try #require(WorkoutLibrary.templates(in: .threshold).first)
        await app.rideWorkoutNow(template: template, session: nil)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        ride.start()
        let first = ride.player?.currentIndex
        RideTouchAction.skip.perform(on: ride)
        #expect(ride.player?.currentIndex != first)
        RideTouchAction.lowerTarget.perform(on: ride)
        #expect(abs((ride.player?.intensity ?? 0) - 0.95) < 0.001)
        RideTouchAction.erg.perform(on: ride)
        #expect(ride.player?.isErgPaused == true)
        RideTouchAction.pause.perform(on: ride)
        #expect(ride.isPaused && RideTouchAction.pause.label(ride) == "Resume")
        ride.discard()

        // On the road with virtual shifting, the same two buttons shift.
        app.closeZephyrRide()
        app.startZephyrRide(route: try #require(EngineRoutes.route(id: "polder-loop")))
        let road = try #require(app.zephyrRide)
        road.worldLoading(.ready)
        road.start()
        road.setFeel(TrainerFeel(virtualShifting: true), keep: false)
        #expect(RideTouchAction.shown(for: road, compact: false) == [.pause, .lap, .shiftDown, .shiftUp])
        RideTouchAction.shiftUp.perform(on: road)
        RideTouchAction.shiftUp.perform(on: road)
        RideTouchAction.shiftDown.perform(on: road)
        #expect(road.gear == VirtualGears.neutral + 1)
        road.discard()
    }
}
