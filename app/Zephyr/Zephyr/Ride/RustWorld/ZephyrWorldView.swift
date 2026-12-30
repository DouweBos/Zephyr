// Ride/RustWorld/ZephyrWorldView.swift
// Zephyr
//
// The ride drawn in the ride engine: starts it with the ride, poses the scene on every display refresh and sends it,
// and shows the engine's layer (a dark cover until then). Says when the engine has gone.

#if os(macOS)
import AppKit
import QuartzCore
import SwiftUI
import ZephyrKit

struct ZephyrWorldView: View {
    /// The road being ridden and where on it, read every frame: a free ride's road grows as it goes.
    let route: () -> Route
    let distance: () -> Double
    let cadence: () -> Double
    let speed: () -> Double
    /// The rider's power and FTP, so the riders get out of the saddle to sprint when they do.
    var power: () -> Double? = { nil }
    var ftp: Double?
    var group: () -> GroupRide? = { nil }
    /// The rider the camera follows when it isn't you (a race watched after your line); the tiles stream round them.
    var watching: () -> Int? = { nil }
    /// The hour and weather, read every frame.
    var atmosphere: () -> Atmosphere = { .afternoon }
    /// The ride's camera, read every frame.
    var camera: () -> RideCamera = { .chase }
    /// The rider's Garage look.
    var look: RiderLook?
    var showsNameTags = true
    /// The ride's gallery, whose stills it asks the renderer for.
    var gallery: RideGallery?
    /// The rider's imported islands' files, moored off Aeolia in the engine's world as in ZephyrKit's.
    var islands: [Data] = []
    var title = "Zephyr Ride"
    /// How far the world has got, as it changes.
    var onLoad: (WorldLoad) -> Void = { _ in }
    /// The engine couldn't start or build the world: the ride screen shows the flat ride view instead.
    var onGone: () -> Void = {}
    @State private var driver: WorldDriver?

    var body: some View {
        Group {
            switch driver?.phase {
            case .engine:
                if let driver {
                    RustWorldSurface(view: driver.world.surface)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            case .starting, .gone, nil:
                OpeningWorldCover()
            }
        }
        .overlay {
            EllipticalGradient(colors: [.clear, Theme.World.vignette.opacity(0.6)], center: .center,
                               startRadiusFraction: 0.42, endRadiusFraction: 0.9)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .onChange(of: showsNameTags) { driver?.scene.showsNameTags = showsNameTags }
        .onChange(of: driver?.phase) { if driver?.phase == .gone { onGone() } }
        .onAppear(perform: start)
        .onDisappear {
            driver?.stop()
            driver = nil
        }
        .accessibilityLabel("The road ahead on \(title)")
    }

    private func start() {
        guard driver == nil else { return }
        let scene = WorldScene(look: look)
        scene.ftp = ftp
        scene.showsNameTags = showsNameTags
        let driver = WorldDriver(scene: scene) { scene, dt in
            scene.atmosphere = atmosphere()
            scene.cameraMode = camera()
            scene.update(route: route(), distance: distance(), cadence: cadence(), speed: speed(), power: power(),
                         group: group(), watching: watching(), dt: dt)
        }
        driver.onLoad = onLoad
        driver.gallery = gallery
        driver.world.onSnapped = { [weak gallery] id, ok in gallery?.written(id, ok: ok) }
        driver.start(islands: islands)
        self.driver = driver
    }
}

/// Poses the scene and feeds the engine once per display refresh, for as long as the ride screen shows.
@MainActor
@Observable
final class WorldDriver: NSObject {
    @ObservationIgnored let scene: WorldScene
    @ObservationIgnored let world = RustWorld()
    private(set) var phase = RustWorld.Phase.starting
    @ObservationIgnored var onLoad: (WorldLoad) -> Void = { _ in }
    @ObservationIgnored var gallery: RideGallery?
    @ObservationIgnored private let pose: (WorldScene, Float) -> Void
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var last: CFTimeInterval?
    @ObservationIgnored private var load: WorldLoad?

    init(scene: WorldScene, pose: @escaping (WorldScene, Float) -> Void) {
        self.scene = scene
        self.pose = pose
    }

    func start(islands: [Data]) {
        world.start(islands: islands)
        let link = NSScreen.main?.displayLink(target: self, selector: #selector(frame(_:)))
        link?.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
        world.stop()
    }

    @objc private func frame(_ link: CADisplayLink) {
        let dt = Float(min(0.1, last.map { link.timestamp - $0 } ?? 1 / 60))
        last = link.timestamp
        pose(scene, dt)
        world.feed(scene)
        // Asked once the renderer is there to draw them; until then they wait.
        for request in world.isConnected ? gallery?.takeRequests() ?? [] : [] {
            guard let still = scene.stillCamera(for: request.moment) else {
                gallery?.written(request.id, ok: false)
                continue
            }
            world.snap(request.id, camera: still, to: request.file)
        }
        if world.phase != phase { phase = world.phase }
        let rounded = world.load.rounded
        if rounded != load {
            load = rounded
            onLoad(rounded)
        }
    }
}

/// What the ride screen shows under the loading card while the engine starts, as dark as its own cover.
struct OpeningWorldCover: View {
    var body: some View {
        Theme.World.cover.accessibilityHidden(true)
    }
}

#Preview("Opening the world") {
    OpeningWorldCover()
        .frame(width: 960, height: 540)
}

#endif

extension WorldLoad {
    /// To the percent, so the loading card redraws as it moves rather than every frame.
    var rounded: WorldLoad {
        if case let .building(fraction) = self { return .building((fraction * 100).rounded() / 100) }
        return self
    }
}
