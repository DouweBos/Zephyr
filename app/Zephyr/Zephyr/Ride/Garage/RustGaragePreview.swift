// Ride/Garage/RustGaragePreview.swift
// Zephyr
//
// The Garage's stage on the Mac, drawn by the Rust ride engine: the rider standing on Polder Loop in their look, the
// camera circling them slowly as a turntable would, dragged round by the rider. A new look re-dresses them in place.

#if os(macOS)
import AppKit
import QuartzCore
import RealityKit
import simd
import SwiftUI
import ZephyrKit

struct RustGaragePreview: View {
    let look: RiderLook
    /// The imported islands, so the Garage builds the same world a ride does and the engine keeps it for one.
    var islands: [Data] = []
    @State private var driver: GarageDriver?
    @State private var dragged: CGFloat = 0

    var body: some View {
        ZStack {
            Theme.World.cover
            if let driver, driver.isDrawing {
                RustWorldSurface(view: driver.world.surface)
            }
        }
        .onAppear {
            guard driver == nil else { return }
            let driver = GarageDriver(look: look)
            driver.start(islands: islands)
            self.driver = driver
        }
        .onDisappear {
            driver?.stop()
            driver = nil
        }
        .onChange(of: look) { driver?.dress(look) }
        .gesture(DragGesture().onChanged { drag in
            driver?.turn(by: Float(drag.translation.width - dragged) * 0.01)
            dragged = drag.translation.width
        }.onEnded { _ in dragged = 0 })
        .accessibilityElement()
        .accessibilityLabel("Your rider: \(look.build.title), \(look.jersey.title) \(look.design.title) kit, \(look.frame.title) bike")
    }
}

@MainActor
@Observable
final class GarageDriver: NSObject {
    @ObservationIgnored let world = RustWorld()
    private(set) var isDrawing = false
    @ObservationIgnored private var scene: WorldScene
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var last: CFTimeInterval?
    /// Radians the camera has circled from its three-quarter start.
    @ObservationIgnored private var angle: Float = 0
    @ObservationIgnored private let route = RouteLibrary.route(id: GarageDriver.routeID)

    /// A quiet stretch of the polder by the water, as the Garage's recordings use.
    static let routeID = "polder-loop"
    static let distance = 3000.0
    /// The camera's distance from the rider and height over the road, as the RealityKit stage frames them.
    static let orbitRadius: Float = 4.5
    static let orbitHeight: Float = 1.45
    static let aimHeight: Float = 0.75

    init(look: RiderLook) {
        scene = WorldScene(look: look)
    }

    func start(islands: [Data]) {
        world.start(islands: islands)
        isDrawing = world.phase == .engine
        let link = NSScreen.main?.displayLink(target: self, selector: #selector(frame(_:)))
        link?.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
        world.stop()
    }

    func dress(_ look: RiderLook) {
        scene = WorldScene(look: look)
        world.redress()
    }

    func turn(by radians: Float) {
        angle += radians
    }

    @objc private func frame(_ link: CADisplayLink) {
        guard let route else { return }
        let dt = Float(min(0.1, last.map { link.timestamp - $0 } ?? 1 / 60))
        last = link.timestamp
        angle += dt * 0.3
        scene.update(route: route, distance: Self.distance, cadence: 0, speed: 0, dt: dt)
        let here = route.position(at: Self.distance)
        let rider = scene.avatar.root.position(relativeTo: nil)
        let forward = SIMD3(Float(cos(here.heading)), 0, Float(-sin(here.heading)))
        let right = SIMD3(Float(sin(here.heading)), 0, Float(cos(here.heading)))
        // Starts at the front three-quarter, as the stage's camera did.
        let around = angle + 0.7
        let eye = rider + (forward * cos(around) + right * sin(around)) * Self.orbitRadius + [0, Self.orbitHeight, 0]
        scene.cameraOverride = Self.lookAt(from: eye, to: rider + [0, Self.aimHeight, 0])
        world.feed(scene)
    }

    /// Camera-to-world for a camera at `eye` looking at `target` (−z forward, y up), as RealityKit's look(at:) gives.
    static func lookAt(from eye: SIMD3<Float>, to target: SIMD3<Float>) -> simd_float4x4 {
        let back = simd_normalize(eye - target)
        let right = simd_normalize(simd_cross([0, 1, 0], back))
        let up = simd_cross(back, right)
        return simd_float4x4(SIMD4(right, 0), SIMD4(up, 0), SIMD4(back, 0), SIMD4(eye, 1))
    }
}
#endif
