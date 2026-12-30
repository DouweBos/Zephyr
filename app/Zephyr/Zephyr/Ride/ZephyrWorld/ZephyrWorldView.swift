// Ride/ZephyrWorld/ZephyrWorldView.swift
// Zephyr
//
// The ride drawn by Zephyr World: starts the renderer with the ride, poses the scene on every display refresh and
// streams it, and shows the renderer's layer (a dark cover until then). Says when the renderer has gone.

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
    var title = "Zephyr Ride"
    /// How far the world has got, as it changes.
    var onLoad: (WorldLoad) -> Void = { _ in }
    /// Zephyr World quit or gave up: the ride screen shows the flat ride view instead.
    var onGone: () -> Void = {}
    @State private var driver: WorldDriver?

    var body: some View {
        Group {
            switch driver?.phase {
            case let .surface(id):
                ZephyrWorldSurface(contextID: id) { size, scale in
                    driver?.world.resize(width: size.width, height: size.height, scale: scale)
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            case .engine:
                if let rust = driver?.world as? RustWorld {
                    RustWorldSurface(view: rust.surface)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            case .ownWindow:
                RideHandedOffCard()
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
        WorldWarmUp.shared.cancel()
        let scene = WorldScene(look: look)
        scene.ftp = ftp
        scene.showsNameTags = showsNameTags
        let driver = WorldDriver(scene: scene) { scene, dt in
            scene.atmosphere = atmosphere()
            scene.cameraMode = camera()
            scene.update(route: route(), distance: distance(), cadence: cadence(), speed: speed(), power: power(),
                         group: group(), watching: watching(), dt: dt)
            return route().position(at: scene.focusDistance)
        }
        driver.onLoad = onLoad
        driver.gallery = gallery
        driver.world.onSnapped = { [weak gallery] id, ok in gallery?.written(id, ok: ok) }
        driver.start()
        self.driver = driver
    }
}

/// Poses the scene and feeds Zephyr World once per display refresh, for as long as the ride screen shows.
@MainActor
@Observable
final class WorldDriver: NSObject {
    @ObservationIgnored let scene: WorldScene
    @ObservationIgnored let world: any WorldRenderer = WorldRenderers.make()
    private(set) var phase = ZephyrWorld.Phase.starting
    @ObservationIgnored var onLoad: (WorldLoad) -> Void = { _ in }
    @ObservationIgnored var gallery: RideGallery?
    @ObservationIgnored private let pose: (WorldScene, Float) -> RoutePosition
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var last: CFTimeInterval?
    @ObservationIgnored private var load: WorldLoad?

    init(scene: WorldScene, pose: @escaping (WorldScene, Float) -> RoutePosition) {
        self.scene = scene
        self.pose = pose
    }

    func start() {
        world.start()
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
        let here = pose(scene, dt)
        world.feed(scene, x: here.x, y: here.y)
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

/// What the ride screen shows under the loading card while Zephyr World starts, as dark as the renderer's own cover.
struct OpeningWorldCover: View {
    var body: some View {
        Theme.World.cover.accessibilityHidden(true)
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
#endif

extension WorldLoad {
    /// To the percent, so the loading card redraws as it moves rather than every frame.
    var rounded: WorldLoad {
        if case let .building(fraction) = self { return .building((fraction * 100).rounded() / 100) }
        return self
    }
}
