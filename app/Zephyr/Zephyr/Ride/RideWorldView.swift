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
    /// The hour and weather, read every frame; stills keep the afternoon.
    var atmosphere: () -> Atmosphere = { .afternoon }
    var cameraCycle = 0
    /// The rider's Garage look.
    var look: RiderLook?
    var showsNameTags = true
    var title = "Zephyr Ride"
    /// The ride itself, rather than a still: on the Mac it also drives Zephyr World when that's available.
    var isRide = false
    /// How far the world has got, as it changes: Zephyr World loading, or the built-in world ready at once.
    var onLoad: (WorldLoad) -> Void = { _ in }
    /// Zephyr World quit or gave up: the ride screen shows the flat ride view instead.
    var onGone: () -> Void = {}
    @State private var scene: WorldScene?
    #if os(macOS)
    @State private var zephyrWorld: ZephyrWorld?
    @State private var worldPhase: ZephyrWorld.Phase?
    @State private var worldLoad: WorldLoad?
    #endif
    /// Zephyr World is drawing the ride, so this view stops drawing it too and only keeps the island streaming.
    @State private var handedOff = false
    @State private var subscription: EventSubscription?

    var body: some View {
        RealityView { content in
            let scene = WorldScene(look: look)
            scene.ftp = ftp
            scene.showsNameTags = showsNameTags
            content.add(scene.root)
            content.camera = .virtual
            content.renderingEffects.antialiasing = .multisample4X
            scene.update(route: route(), distance: distance(), cadence: cadence(), speed: speed(), dt: 1)
            subscription = content.subscribe(to: SceneEvents.Update.self) { event in
                MainActor.assumeIsolated {
                    scene.atmosphere = atmosphere()
                    scene.update(route: route(), distance: distance(), cadence: cadence(), speed: speed(), power: power(),
                                 group: group(), dt: Float(event.deltaTime))
                    #if os(macOS)
                    let here = route().position(at: distance())
                    zephyrWorld?.feed(scene, x: here.x, y: here.y)
                    let phase = zephyrWorld?.phase
                    let drawn = phase != nil && phase != .gone
                    if drawn != handedOff {
                        handedOff = drawn
                        scene.root.isEnabled = !drawn
                    }
                    if phase != worldPhase { worldPhase = phase }
                    if let load = zephyrWorld?.load.rounded, load != worldLoad {
                        worldLoad = load
                        onLoad(load)
                    }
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
        .onChange(of: worldPhase) { if worldPhase == .gone { onGone() } }
        #endif
        .onChange(of: showsNameTags) { scene?.showsNameTags = showsNameTags }
        .onAppear {
            #if os(macOS)
            if isRide, ZephyrWorld.isAvailable {
                WorldWarmUp.shared.cancel()
                let world = ZephyrWorld()
                world.start()
                zephyrWorld = world
                return
            }
            #endif
            onLoad(.ready)
        }
        #if os(macOS)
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

/// What the ride screen shows under the loading card while Zephyr World starts, as dark as the renderer's own cover.
struct OpeningWorldCover: View {
    var body: some View {
        Theme.World.cover.accessibilityHidden(true)
    }
}

extension WorldLoad {
    /// To the percent, so the loading card redraws as it moves rather than every frame.
    var rounded: WorldLoad {
        if case let .building(fraction) = self { return .building((fraction * 100).rounded() / 100) }
        return self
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
