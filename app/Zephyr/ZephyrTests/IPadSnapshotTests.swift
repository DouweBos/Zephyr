import AppKit
import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// The iPad's screens at regular and compact width, and the ride's device layouts, rendered on the Mac with the size
/// class an iPad reports, to `build/snapshots/ipad/`.
@MainActor
struct IPadSnapshotTests {
    private let landscape = CGSize(width: 1180, height: 820)
    private let portrait = CGSize(width: 820, height: 1180)
    private let phone = CGSize(width: 402, height: 874)

    static func render(_ view: some View, name: String, size: CGSize, regular: Bool = true, settle: Double = 0.4) throws {
        let host = NSHostingView(rootView: view
            .frame(width: size.width, height: size.height)
            .background(Theme.background)
            .environment(\.horizontalSizeClass, regular ? .regular : .compact)
            .environment(\.colorScheme, .light))
        host.appearance = NSAppearance(named: .aqua)
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now.addingTimeInterval(settle))
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try SnapshotWriter.save(try #require(bitmap.cgImage), name: name, in: "ipad")
    }

    @Test func theIPadScreensRender() throws {
        let app = AppSession.mock()
        try Self.render(NavigationStack { PlanView() }.environment(app), name: "plan-landscape", size: landscape)
        try Self.render(NavigationStack { LibraryView() }.environment(app), name: "library-landscape", size: landscape)
        try Self.render(NavigationStack { ProgressScreen() }.environment(app), name: "progress-landscape", size: landscape)
        // Upright, Plan still has the room for its detail; Progress, under 1000 points, stacks.
        try Self.render(NavigationStack { PlanView() }.environment(app), name: "plan-portrait", size: portrait)
        try Self.render(NavigationStack { ProgressScreen() }.environment(app), name: "progress-portrait", size: portrait)
        // Split View's narrow side: compact, the iPhone's single column.
        try Self.render(NavigationStack { PlanView() }.environment(app), name: "plan-split-compact",
                        size: CGSize(width: 507, height: 820), regular: false)
        try Self.render(NavigationStack { LibraryView() }.environment(app), name: "library-split-compact",
                        size: CGSize(width: 507, height: 820), regular: false)
    }

    @Test func theRideLayoutsRender() async throws {
        let app = AppSession.mock()
        let template = try #require(WorkoutLibrary.templates(in: .threshold).first)
        await app.rideWorkoutNow(template: template, session: nil)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        ride.start()
        for _ in 1...600 { ride.tick(dt: 0.1) }
        MinimapBackdrop.prepare()

        let shapes: [RideShape] = [
            RideShape(name: "ride-pad-portrait", device: .pad, size: CGSize(width: 1032, height: 1376)),
            RideShape(name: "ride-phone-holder", device: .phone, size: phone),
            RideShape(name: "ride-phone-landscape", device: .phone, size: CGSize(width: phone.height, height: phone.width)),
            RideShape(name: "ride-phone-numbers-only", device: .phone, size: phone, showsWorld: false),
            RideShape(name: "ride-pad-split-compact", device: .pad, size: CGSize(width: 507, height: 1032))
        ]
        for shape in shapes {
            let layout = RideDeviceLayout.resolve(device: shape.device, size: shape.size)
            try Self.render(RideDeviceMock(ride: ride, layout: layout, size: shape.size, showsWorld: shape.showsWorld).environment(app),
                            name: shape.name, size: shape.size,
                            regular: shape.device == .pad && shape.size.width >= RideDeviceLayout.padCompactWidth)
        }
        // The stand's touch bar, over the world, under the Mac's HUD.
        try Self.render(RideTouchBar(ride: ride, showsWorkouts: .constant(false), numbersOnly: .constant(false))
            .environment(app).padding().background(Theme.World.sky), name: "ride-touch-bar-stand", size: CGSize(width: 900, height: 110))
        try Self.render(RideTouchBar(ride: ride, showsWorkouts: .constant(false), numbersOnly: .constant(false))
            .environment(app).padding(.vertical).background(Theme.World.sky), name: "ride-touch-bar-phone", size: CGSize(width: 402, height: 104))

        ride.finish()
        try Self.render(ScrollView { RideSummaryCard(ride: ride) {}.padding() }.environment(app).background(Theme.World.sky),
                        name: "ride-phone-summary", size: CGSize(width: phone.width, height: 1400), settle: 1)
        ride.discard()
    }
}

private struct RideShape {
    let name: String
    let device: RideDeviceKind
    let size: CGSize
    var showsWorld = true
}

/// The ride screen's panels where RideScreen puts them, with sky in place of the world the engine draws on a device.
private struct RideDeviceMock: View {
    let ride: ZephyrRideSession
    let layout: RideDeviceLayout
    let size: CGSize
    let showsWorld: Bool

    var body: some View {
        let frames = layout.frames(in: size, showsWorld: showsWorld)
        ZStack(alignment: .topLeading) {
            Theme.background
            if let rect = frames.world {
                Theme.World.sky.frame(width: rect.width, height: rect.height).offset(x: rect.minX, y: rect.minY)
            }
            if let rect = frames.panel {
                RideDevicePanel(ride: ride, layout: layout, showsWorld: showsWorld, width: rect.width)
                    .frame(width: rect.width, height: rect.height).offset(x: rect.minX, y: rect.minY)
            }
            if let rect = frames.bar {
                RideTouchBar(ride: ride, showsWorkouts: .constant(false), numbersOnly: .constant(!showsWorld), showsWorld: showsWorld)
                    .frame(width: rect.width, height: rect.height).offset(x: rect.minX, y: rect.minY)
            }
        }
    }
}
