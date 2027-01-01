// Ride/RustWorld/ZephyrWorldView.swift
// Zephyr
//
// The ride drawn in the ride engine: starts it with the ride, has it pose the riders and camera on every display
// refresh, and shows the engine's layer (a dark cover until then). Says when the engine has gone. The Mac, iPad and
// iPhone alike; the devices cap the frame rate by their quality tier.

#if os(macOS)
import AppKit
#else
import UIKit
#endif
import OSLog
import QuartzCore
import SwiftUI
import ZephyrKit

struct ZephyrWorldView: View {
    /// The ride the engine poses, with its camera, light and gallery.
    let ride: ZephyrRideSession
    /// The rider's Garage look.
    var look: RiderLook?
    /// The rider's imported islands' files, moored off Aeolia in the engine's world as in ZephyrKit's.
    var islands: [Data] = []
    var title = "Zephyr Ride"
    /// The device's quality tier: the engine's resolution and ground cover, and the display link's frame rate.
    var quality = RideQuality.full
    /// The fixed rate an iPad or iPhone draws and steps the ride at; nil on the Mac, which follows its display.
    var frameRate: Int?
    /// Each refresh once the world is in: the gap since the last, the last frame's own work and the time, in seconds.
    var onFrame: ((TimeInterval, TimeInterval, TimeInterval) -> Void)?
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
        .onChange(of: driver?.phase) { if driver?.phase == .gone { onGone() } }
        .onChange(of: quality) { driver?.setQuality(quality) }
        .onChange(of: frameRate) { driver?.setFrameRate(frameRate) }
        .onAppear(perform: start)
        .onDisappear {
            driver?.stop()
            driver = nil
        }
        .accessibilityLabel("The road ahead on \(title)")
    }

    private func start() {
        guard driver == nil else { return }
        let driver = WorldDriver(ride: ride, look: look)
        driver.onLoad = onLoad
        driver.onFrame = onFrame
        driver.world.onSnapped = { [weak gallery = ride.gallery] id, ok in gallery?.written(id, ok: ok) }
        driver.setQuality(quality)
        driver.setFrameRate(frameRate)
        driver.start(islands: islands)
        self.driver = driver
    }
}

/// Has the engine pose the ride and draw once per display refresh, for as long as the ride screen shows.
@MainActor
@Observable
final class WorldDriver: NSObject {
    @ObservationIgnored let world = RustWorld()
    private(set) var phase = RustWorld.Phase.starting
    @ObservationIgnored var onLoad: (WorldLoad) -> Void = { _ in }
    @ObservationIgnored var onFrame: ((TimeInterval, TimeInterval, TimeInterval) -> Void)?
    @ObservationIgnored private let ride: ZephyrRideSession
    @ObservationIgnored private let look: RiderLook?
    @ObservationIgnored private var link: CADisplayLink?
    @ObservationIgnored private var last: CFTimeInterval?
    @ObservationIgnored private var load: WorldLoad?
    /// How long the last frame's work took, to tell a slow frame from a main thread held elsewhere.
    @ObservationIgnored private var took: CFTimeInterval = 0
    /// The last couple of seconds' refresh intervals, logged as a pacing line to check the rate holds steady.
    @ObservationIgnored private var gaps: [CFTimeInterval] = []
    @ObservationIgnored private var works: [CFTimeInterval] = []
    private static let log = Logger(subsystem: "dev.houwert.zephyr", category: "WorldFrames")
    /// Frames, the ride's advance and the engine's pose and draw as intervals in Instruments' Points of Interest.
    private static let signposter = OSSignposter(subsystem: "dev.houwert.zephyr", category: .pointsOfInterest)

    init(ride: ZephyrRideSession, look: RiderLook?) {
        self.ride = ride
        self.look = look
    }

    func start(islands: [Data]) {
        // Dressed as the engine opens, off the main thread; `frame` re-dresses only when the look changes.
        dressed = .some(look)
        world.start(islands: islands, kits: RiderKits.all(look: look))
        #if os(macOS)
        let link = NSScreen.main?.displayLink(target: self, selector: #selector(frame(_:)))
        #else
        let link: CADisplayLink? = CADisplayLink(target: self, selector: #selector(frame(_:)))
        #endif
        link?.preferredFrameRateRange = frameRates
        link?.add(to: .main, forMode: .common)
        self.link = link
    }

    @ObservationIgnored private var quality = RideQuality.full
    @ObservationIgnored private var frameRate: Int?

    /// A hot iPad or iPhone draws at a lower resolution; the engine holds the tier's budget.
    func setQuality(_ quality: RideQuality) {
        self.quality = quality
        world.setQuality(quality)
        link?.preferredFrameRateRange = frameRates
    }

    /// An iPad or iPhone locks the display link to one rate, ProMotion too, so pacing never wanders between 60 and 30.
    func setFrameRate(_ rate: Int?) {
        guard rate != frameRate else { return }
        if let rate { Self.log.debug("frame rate locked to \(rate, privacy: .public) Hz (was \(self.frameRate ?? 0, privacy: .public))") }
        frameRate = rate
        gaps.removeAll(keepingCapacity: true)
        works.removeAll(keepingCapacity: true)
        last = nil
        link?.preferredFrameRateRange = frameRates
    }

    private var frameRates: CAFrameRateRange {
        if let frameRate {
            let rate = Float(frameRate)
            return CAFrameRateRange(minimum: rate, maximum: rate, preferred: rate)
        }
        let rate = Float(quality.frameRate)
        return CAFrameRateRange(minimum: rate / 2, maximum: rate, preferred: rate)
    }

    func stop() {
        link?.invalidate()
        link = nil
        world.stop()
    }

    private func logPacing(_ gap: CFTimeInterval) {
        gaps.append(gap)
        works.append(took)
        guard gaps.count >= 120 else { return }
        let work = Int((works.sorted()[works.count / 2] * 1000).rounded())
        works.removeAll(keepingCapacity: true)
        let ms = gaps.map { $0 * 1000 }.sorted()
        let pick = { (q: Double) in Int(ms[Int(Double(ms.count - 1) * q)].rounded()) }
        let target = frameRate.map { 1000 / Double($0) } ?? 1000 / 60
        let uneven = ms.filter { abs($0 - target) > target * 0.25 }.count
        let rate = frameRate ?? 0, p10 = pick(0.1), p50 = pick(0.5), p90 = pick(0.9), count = ms.count
        // swiftlint:disable:next line_length
        Self.log.debug("pacing \(rate, privacy: .public) Hz: \(count, privacy: .public) frames, gaps p10 \(p10, privacy: .public) p50 \(p50, privacy: .public) p90 \(p90, privacy: .public) ms, \(uneven, privacy: .public) off the rate; frame work p50 \(work, privacy: .public) ms")
        gaps.removeAll(keepingCapacity: true)
    }

    /// Who the riders were last dressed for; kits go to the engine only when that changes.
    @ObservationIgnored private var dressed: RiderLook??

    @objc private func frame(_ link: CADisplayLink) {
        let gap = last.map { link.timestamp - $0 } ?? frameRate.map(RideFrameRate.frameTime) ?? 1 / 60
        // At a fixed rate the ride steps by whole frames of it, so motion stays even; the Mac steps by the gap.
        let dt = Float(frameRate.map { RideFrameRate.step(gap: gap, rate: $0) } ?? min(0.1, gap))
        last = link.timestamp
        logPacing(gap)
        if world.load == .ready { onFrame?(gap, took, link.timestamp) }
        // A refresh missed with our own frame short means the main thread was held elsewhere: say how long ours took.
        if gap > (frameRate.map { 1.5 / Double($0) } ?? 0.04), world.load == .ready {
            Self.log.debug("\(Int(gap * 1000), privacy: .public) ms between frames; the last took \(Int(self.took * 1000), privacy: .public) ms")
        }
        let began = CACurrentMediaTime()
        let interval = Self.signposter.beginInterval("Frame")
        defer {
            Self.signposter.endInterval("Frame", interval)
            took = CACurrentMediaTime() - began
        }
        if dressed != .some(look), world.dress(RiderKits.all(look: look)) { dressed = .some(look) }
        world.light(ride.atmosphere)
        // The ride runs on by this frame's time before it's posed, so the riders glide between the sim's ticks.
        if world.isConnected { Self.signposter.withIntervalSignpost("Advance") { ride.advanceFrame(dt: Double(dt)) } }
        let posed = Self.signposter.withIntervalSignpost("Pose") { world.pose(ride.engine, dt: dt, camera: ride.worldCamera) }
        if let posed { ride.drawn(posed) }
        // Asked once the renderer is there to draw them; until then they wait.
        for request in world.isConnected ? ride.gallery.takeRequests() : [] {
            world.snap(request.id, moment: request.moment, to: request.file)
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

extension WorldLoad {
    /// To the percent, so the loading card redraws as it moves rather than every frame.
    var rounded: WorldLoad {
        if case let .building(fraction) = self { return .building((fraction * 100).rounded() / 100) }
        return self
    }
}
