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
    var cameraCycle = 0
    var title = "Zephyr Ride"
    /// The ride itself, rather than a still: on the Mac it also drives Zephyr World when that's available.
    var isRide = false
    @State private var scene: WorldScene?
    #if os(macOS)
    @State private var zephyrWorld: ZephyrWorld?
    #endif
    @State private var subscription: EventSubscription?

    var body: some View {
        RealityView { content in
            let scene = WorldScene()
            content.add(scene.root)
            content.camera = .virtual
            content.renderingEffects.antialiasing = .multisample4X
            scene.update(route: route(), distance: distance(), cadence: cadence(), speed: speed(), dt: 1)
            subscription = content.subscribe(to: SceneEvents.Update.self) { event in
                MainActor.assumeIsolated {
                    scene.update(route: route(), distance: distance(), cadence: cadence(), speed: speed(),
                                 dt: Float(event.deltaTime))
                    #if os(macOS)
                    let here = route().position(at: distance())
                    zephyrWorld?.feed(scene, x: here.x, y: here.y)
                    #endif
                }
            }
            self.scene = scene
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
