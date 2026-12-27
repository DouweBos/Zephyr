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
    #endif
    /// Zephyr World is drawing the ride, so this view stops drawing it too and only keeps the island streaming.
    @State private var handedOff = false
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
                    let connected = zephyrWorld?.isConnected == true
                    if connected != handedOff {
                        handedOff = connected
                        scene.root.isEnabled = !connected
                    }
                    #endif
                }
            }
            self.scene = scene
        }
        .overlay {
            if handedOff { RideHandedOffCard() }
        }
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

extension RideWorldView {
    /// A still view of a route, for previews and the route page.
    init(route: Route, at distance: Double) {
        self.init(route: { route }, distance: { distance }, cadence: { 85 }, speed: { 0 }, title: route.name)
    }
}

/// What Zephyr's window shows while Zephyr World draws the ride.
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
