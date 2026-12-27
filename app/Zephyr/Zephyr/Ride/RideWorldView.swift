// Ride/RideWorldView.swift
// Zephyr
//
// The world in a RealityView: built once, moved every frame to where the ride has got to.

import RealityKit
import SwiftUI
import ZephyrKit

struct RideWorldView: View {
    /// The road being ridden and where on it, read every frame: a free ride's road grows as it goes.
    let route: () -> Route
    let distance: () -> Double
    let cadence: () -> Double
    let speed: () -> Double
    /// The rider's power and FTP, so the riders get out of the saddle to sprint when they do.
    var power: () -> Double? = { nil }
    var ftp: Double?
    /// The riders round you; stills have none and show the group at its starting places.
    var group: () -> GroupRide? = { nil }
    var cameraCycle = 0
    var title = "Zephyr Ride"
    /// The ride itself, rather than a still: on the Mac it also drives Zephyr World when that's available.
    var isRide = false
    @State private var scene: WorldScene?
    #if os(macOS)
    @State private var zephyrWorld: ZephyrWorld?
    @State private var worldPhase: ZephyrWorld.Phase?
    #endif
    @State private var subscription: EventSubscription?

    var body: some View {
        RealityView { content in
            let scene = WorldScene()
            scene.ftp = ftp
            content.add(scene.root)
            content.camera = .virtual
            content.renderingEffects.antialiasing = .multisample4X
            scene.update(route: route(), distance: distance(), cadence: cadence(), speed: speed(), dt: 1)
            subscription = content.subscribe(to: SceneEvents.Update.self) { event in
                MainActor.assumeIsolated {
                    scene.update(route: route(), distance: distance(), cadence: cadence(), speed: speed(), power: power(),
                                 group: group(), dt: Float(event.deltaTime))
                    #if os(macOS)
                    let here = route().position(at: distance())
                    zephyrWorld?.feed(scene, x: here.x, y: here.y)
                    let phase = zephyrWorld?.phase
                    let drawn = phase != nil && phase != .gone
                    // While Zephyr World draws the ride this view only keeps the island streaming, so it disables all but
                    // the camera (tiles streamed in since included): a camera disabled and enabled again stays dark.
                    for child in scene.root.children where child !== scene.camera && child.isEnabled == drawn {
                        child.isEnabled = !drawn
                    }
                    if phase != worldPhase { worldPhase = phase }
                    #endif
                }
            }
            self.scene = scene
        }
        #if os(macOS)
        .overlay { zephyrWorldOverlay }
        #endif
        .overlay {
            EllipticalGradient(colors: [.clear, Theme.World.vignette.opacity(0.6)], center: .center,
                               startRadiusFraction: 0.42, endRadiusFraction: 0.9)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .onChange(of: cameraCycle) { scene?.cycleCamera() }
        #if os(macOS)
        .onAppear {
            guard isRide, ZephyrWorld.isAvailable else { return }
            let world = ZephyrWorld()
            world.start()
            zephyrWorld = world
        }
        .onDisappear {
            zephyrWorld?.stop()
            zephyrWorld = nil
        }
        #endif
        .accessibilityLabel("The road ahead on \(title)")
    }
}

#if os(macOS)
extension RideWorldView {
    /// Zephyr World's frames once it shares them, a dark cover until then, or a card while it draws in its own window.
    @ViewBuilder private var zephyrWorldOverlay: some View {
        switch worldPhase {
        case .starting:
            OpeningWorldCover()
        case let .surface(id):
            ZephyrWorldSurface(contextID: id) { size, scale in
                zephyrWorld?.resize(width: size.width, height: size.height, scale: scale)
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        case .ownWindow:
            RideHandedOffCard()
        case .gone, nil:
            EmptyView()
        }
    }
}
#endif

extension RideWorldView {
    /// A still view of a route, for previews and the route page.
    init(route: Route, at distance: Double) {
        self.init(route: { route }, distance: { distance }, cadence: { 85 }, speed: { 0 }, title: route.name)
    }
}

/// What the ride screen shows under the HUD while Zephyr World starts, as dark as the renderer's own cover.
struct OpeningWorldCover: View {
    var body: some View {
        ZStack {
            Theme.World.cover
            ProgressView()
                .controlSize(.large)
                .accessibilityLabel("Opening Zephyr World")
        }
    }
}

/// What Zephyr's window shows while Zephyr World draws the ride in a window of its own.
struct RideHandedOffCard: View {
    var body: some View {
        ZStack {
            Theme.background
            VStack(spacing: 12) {
                Image(systemName: "mountain.2.fill")
                    .font(.largeTitle)
                    .foregroundStyle(Theme.accent)
                Text("Riding in Zephyr World")
                    .font(.title3.weight(.semibold))
                Text("The world is in its own window.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .card()
            .padding()
        }
        .accessibilityElement(children: .combine)
    }
}

#Preview("Opening Zephyr World") {
    OpeningWorldCover()
        .frame(width: 960, height: 540)
}

#Preview("Handed off to Zephyr World") {
    RideHandedOffCard()
        .frame(width: 960, height: 540)
}

#Preview("World, hills") {
    RideWorldView(route: RouteLibrary.route(id: "beech-hills")!, at: 1200)
        .frame(width: 960, height: 540)
}

#Preview("World, alpine") {
    RideWorldView(route: RouteLibrary.route(id: "col-du-vent")!, at: 9000)
        .frame(width: 960, height: 540)
}

#Preview("World, coast") {
    RideWorldView(route: RouteLibrary.route(id: "lighthouse-loop")!, at: 5200)
        .frame(width: 960, height: 540)
}

#Preview("World, polder") {
    RideWorldView(route: RouteLibrary.route(id: "polder-loop")!, at: 3000)
        .frame(width: 960, height: 540)
}
