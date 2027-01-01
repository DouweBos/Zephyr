import AppKit
import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// No two of the ride's HUD cards overlap, and none runs off the screen, at every iPad size (13" and 11", both ways
/// round, Stage Manager windows, Split View) and an iPhone on its side. The cards report their frames as laid out.
@MainActor
struct RideHUDOverlapTests {
    static let sizes: [RideShape] = [
        RideShape(name: "pad-13-landscape", device: .pad, size: CGSize(width: 1376, height: 1032)),
        RideShape(name: "pad-13-portrait", device: .pad, size: CGSize(width: 1032, height: 1376)),
        RideShape(name: "pad-11-landscape", device: .pad, size: CGSize(width: 1210, height: 834)),
        RideShape(name: "pad-11-portrait", device: .pad, size: CGSize(width: 834, height: 1210)),
        RideShape(name: "pad-air-11-landscape", device: .pad, size: CGSize(width: 1180, height: 820)),
        RideShape(name: "pad-mini-landscape", device: .pad, size: CGSize(width: 1133, height: 744)),
        RideShape(name: "pad-mini-portrait", device: .pad, size: CGSize(width: 744, height: 1133)),
        RideShape(name: "stage-manager-1024x768", device: .pad, size: CGSize(width: 1024, height: 768)),
        RideShape(name: "stage-manager-900x740", device: .pad, size: CGSize(width: 900, height: 740)),
        RideShape(name: "stage-manager-760x730", device: .pad, size: CGSize(width: 760, height: 730)),
        RideShape(name: "stage-manager-1000x700", device: .pad, size: CGSize(width: 1000, height: 700)),
        RideShape(name: "stage-manager-800x600", device: .pad, size: CGSize(width: 800, height: 600)),
        RideShape(name: "stage-manager-700x900", device: .pad, size: CGSize(width: 700, height: 900)),
        RideShape(name: "split-view-507x1032", device: .pad, size: CGSize(width: 507, height: 1032)),
        RideShape(name: "phone-landscape", device: .phone, size: CGSize(width: 874, height: 402)),
        RideShape(name: "phone-max-landscape", device: .phone, size: CGSize(width: 956, height: 440))
    ]

    @Test func theStandsRegionsNeverOverlap() {
        for shape in Self.sizes where RideDeviceLayout.resolve(device: .pad, size: shape.size) == .stand {
            let regions = RideStandRegions(in: shape.size).all
            for (index, rect) in regions.enumerated() {
                #expect(CGRect(origin: .zero, size: shape.size).contains(rect), "\(shape.name): \(rect) off screen")
                for other in regions[(index + 1)...] { #expect(!rect.intersects(other), "\(shape.name): \(rect) and \(other)") }
            }
        }
        // Stage Manager windows too short for the columns ride as a phone on its side.
        #expect(RideDeviceLayout.resolve(device: .pad, size: CGSize(width: 1000, height: 700)) == .holderLandscape)
    }

    @Test func noHUDCardsOverlapAtAnySize() async throws {
        let app = AppSession.mock()
        let template = try #require(WorkoutLibrary.templates(in: .threshold).first)
        await app.rideWorkoutNow(template: template, session: nil)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        ride.start()
        for _ in 1...600 { ride.tick(dt: 0.1) }
        MinimapBackdrop.prepare()
        try check(ride, app: app, prefix: "overlap")
        ride.discard()
    }

    /// In Marit's group with a workout on: the group's full list down the right, the pacer's line over it.
    @Test func aFullGroupStillLeavesRoomForTheMapAndControls() async throws {
        await RouteWarmUp.shared.worldRidersReady()
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        let pacer = try #require(app.pacers().first { $0.matches("Marit") })
        let route = try #require(EngineRoutes.route(id: pacer.routeID))
        let template = try #require(WorkoutLibrary.templates(in: .threshold).first)
        let matched = RouteWorkout(steps: template.steps(for: .indoor), ftp: app.training.ftp, physics: app.ridePhysics, route: route, startM: 0)
        app.startZephyrRide(route: route, workout: matched, template: template, pacer: pacer)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        trainer.simulate(power: pacer.wattsPerKg * app.training.profile.weightKg)
        ride.start()
        for _ in 1...3000 { ride.tick(dt: 0.05) }
        #expect(ride.standings.count >= 5)
        MinimapBackdrop.prepare()
        try check(ride, app: app, prefix: "overlap-group")
        ride.discard()
    }

    private func check(_ ride: ZephyrRideSession, app: AppSession, prefix: String) throws {
        for shape in Self.sizes {
            let layout = RideDeviceLayout.resolve(device: shape.device, size: shape.size)
            let cards = try Self.cards(RideDeviceMock(ride: ride, layout: layout, size: shape.size, showsWorld: true).environment(app),
                                       name: "\(prefix)-\(shape.name)", size: shape.size)
            let panel = layout.frames(in: shape.size, showsWorld: true).panel
            // What's seen: a panel's cards past its scroll view's edge are hidden under it.
            let seen = Dictionary(uniqueKeysWithValues: cards.compactMap { id, rect -> (String, CGRect)? in
                let shown = id.hasPrefix("panel.") ? panel.map { $0.intersection(rect) } ?? rect : rect
                return shown.isNull || shown.width < 1 || shown.height < 1 ? nil : (id, shown)
            })
            #expect(seen.count >= 3, "\(shape.name): \(seen.keys.sorted())")
            let screen = CGRect(origin: .zero, size: shape.size).insetBy(dx: -0.5, dy: -0.5)
            let ids = seen.keys.sorted()
            for (index, id) in ids.enumerated() {
                let rect = seen[id]!
                #expect(screen.contains(rect), "\(shape.name) (\(layout)): \(id) \(rect) runs off the screen")
                for other in ids[(index + 1)...] {
                    let overlap = rect.intersection(seen[other]!)
                    #expect(overlap.isNull || overlap.width < 1 || overlap.height < 1,
                            "\(shape.name) (\(layout)): \(id) \(rect) overlaps \(other) \(seen[other]!)")
                }
            }
        }
    }

    /// Renders `view` to `build/snapshots/ipad/` and returns its cards' frames.
    static func cards(_ view: some View, name: String, size: CGSize) throws -> [String: CGRect] {
        let box = FrameBox()
        let host = NSHostingView(rootView: view
            .frame(width: size.width, height: size.height)
            .coordinateSpace(.named(HUDCardFrames.space))
            .onPreferenceChange(HUDCardFrames.self) { frames in MainActor.assumeIsolated { box.frames = frames } }
            .environment(\.horizontalSizeClass, .regular)
            .environment(\.colorScheme, .light))
        host.appearance = NSAppearance(named: .aqua)
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now.addingTimeInterval(0.4))
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try SnapshotWriter.save(try #require(bitmap.cgImage), name: name, in: "ipad")
        return box.frames
    }
}

@MainActor private final class FrameBox {
    var frames: [String: CGRect] = [:]
}

struct RideShape {
    let name: String
    let device: RideDeviceKind
    let size: CGSize
    var showsWorld = true
}

/// The ride screen as RideScreen lays it out on a device, with sky in place of the world the engine draws: the stand's
/// HUD over it, or the panels and touch bar beside it.
struct RideDeviceMock: View {
    let ride: ZephyrRideSession
    let layout: RideDeviceLayout
    let size: CGSize
    let showsWorld: Bool

    var body: some View {
        let frames = layout.frames(in: size, showsWorld: showsWorld)
        ZStack(alignment: .topLeading) {
            Theme.background
            if let rect = frames.world {
                let world = Theme.World.sky.frame(width: rect.width, height: rect.height)
                Group { if layout.floatsHUD { world } else { world.hudCard("world") } }.offset(x: rect.minX, y: rect.minY)
            }
            if layout.floatsHUD {
                RideStandHUD(ride: ride) { touchBar }
            }
            if let rect = frames.panel {
                RideDevicePanel(ride: ride, layout: layout, showsWorld: showsWorld, width: rect.width)
                    .frame(width: rect.width, height: rect.height).offset(x: rect.minX, y: rect.minY)
            }
            if let rect = frames.bar {
                touchBar.hudCard("controls").frame(width: rect.width, height: rect.height).offset(x: rect.minX, y: rect.minY)
            }
        }
        .frame(width: size.width, height: size.height, alignment: .topLeading)
    }

    private var touchBar: some View {
        RideTouchBar(ride: ride, showsWorkouts: .constant(false), numbersOnly: .constant(!showsWorld), showsWorld: showsWorld)
    }
}
