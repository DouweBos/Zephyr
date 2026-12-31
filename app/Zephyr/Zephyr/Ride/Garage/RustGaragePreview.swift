// Ride/Garage/RustGaragePreview.swift
// Zephyr
//
// The Garage's stage on the Mac and iPhone, drawn by the Rust ride engine: the rider standing on Polder Loop in their look, the
// camera circling them slowly as a turntable would, dragged round by the rider. A new look re-dresses them in place.

import QuartzCore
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
    @ObservationIgnored private var look: RiderLook
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var last: CFTimeInterval?
    /// Radians the camera has circled from its three-quarter start.
    @ObservationIgnored private var angle: Float = 0
    @ObservationIgnored private let route = EngineRoutes.route(id: GarageDriver.routeID)
        .flatMap { try? JSONSerialization.data(withJSONObject: $0.engineJSON) }
        .map { String(decoding: $0, as: UTF8.self) }

    /// A quiet stretch of the polder by the water, as the Garage's recordings use.
    static let routeID = "polder-loop"
    static let distance = 3000.0
    /// The camera's distance from the rider and height over the road, as the stage always framed them.
    static let orbitRadius: Float = 4.5
    static let orbitHeight: Float = 1.45
    static let aimHeight: Float = 0.75

    init(look: RiderLook) {
        self.look = look
    }

    func start(islands: [Data]) {
        world.start(islands: islands, kits: RiderKits.you(look: look))
        #if os(macOS)
        let link = NSScreen.main?.displayLink(target: self, selector: #selector(frame(_:)))
        #else
        let link: CADisplayLink? = CADisplayLink(target: self, selector: #selector(frame(_:)))
        #endif
        link?.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
        world.stop()
    }

    func dress(_ look: RiderLook) {
        self.look = look
    }

    func turn(by radians: Float) {
        angle += radians
    }

    @objc private func frame(_ link: CADisplayLink) {
        guard let route else { return }
        let dt = Float(min(0.1, last.map { link.timestamp - $0 } ?? 1 / 60))
        last = link.timestamp
        angle += dt * 0.3
        world.dress(RiderKits.you(look: look))
        // The engine opens off the main thread; the stage shows once it's there.
        if isDrawing != (world.phase == .engine) { isDrawing = world.phase == .engine }
        // Starts at the front three-quarter, as the stage's camera did.
        world.showcase(route, distance: Self.distance, angle: angle + 0.7, radius: Self.orbitRadius, height: Self.orbitHeight,
                       aim: Self.aimHeight)
    }
}
