// Ride/RideWorldView.swift
// Zephyr
//
// The world in a RealityView: built once for the route, moved every frame to where the ride has got to.

import RealityKit
import SwiftUI
import ZephyrKit

struct RideWorldView: View {
    let route: Route
    /// Where the rider is and how fast the legs turn, read every frame.
    let distance: () -> Double
    let cadence: () -> Double
    var cameraCycle = 0
    @State private var scene: WorldScene?
    @State private var subscription: EventSubscription?

    var body: some View {
        RealityView { content in
            let scene = WorldScene(route: route)
            content.add(scene.root)
            content.camera = .virtual
            scene.update(distance: distance(), cadence: cadence(), dt: 1)
            subscription = content.subscribe(to: SceneEvents.Update.self) { event in
                MainActor.assumeIsolated {
                    scene.update(distance: distance(), cadence: cadence(), dt: Float(event.deltaTime))
                }
            }
            self.scene = scene
        }
        .onChange(of: cameraCycle) { scene?.cycleCamera() }
        .accessibilityLabel("The road ahead on \(route.name)")
    }
}

#Preview("World, hills") {
    RideWorldView(route: RouteLibrary.all[6], distance: { 1200 }, cadence: { 90 })
        .frame(width: 960, height: 540)
}

#Preview("World, alpine") {
    RideWorldView(route: RouteLibrary.all[9], distance: { 2400 }, cadence: { 90 })
        .frame(width: 960, height: 540)
}

#Preview("World, coast") {
    RideWorldView(route: RouteLibrary.all[4], distance: { 800 }, cadence: { 90 })
        .frame(width: 960, height: 540)
}
