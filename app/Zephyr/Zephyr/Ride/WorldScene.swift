// Ride/WorldScene.swift
// Zephyr
//
// The RealityKit side of Zephyr Ride: streams the island's terrain tiles and grass round the rider, keeps the sky, sun
// and chase camera with them, and moves the avatar along the road in the cycle lane.

import Foundation
import RealityKit
import simd
import SwiftUI
import ZephyrKit

@MainActor
final class WorldScene {
    enum CameraMode: CaseIterable { case chase, high, side }

    let root = Entity()
    let camera = PerspectiveCamera()
    let avatar: RiderAvatar
    let pack = Pack()
    let nameTags = NameTags()
    /// Names and w/kg over the riders round you (Settings and the ride's controls turn them off).
    var showsNameTags = true
    /// The group as last drawn, for the names Zephyr World puts over it.
    private(set) var group: GroupRide?
    let materials = WorldMaterials()
    /// Night lights and rain, which Zephyr World draws its own of.
    let effects: WeatherEffects
    var cameraMode: CameraMode = .chase
    /// The rider's FTP, for telling a sprint from a hard effort; without it riders only stand on climbs.
    var ftp: Double?
    private(set) var environment: EnvironmentResource?

    private let map = WorldMap.aeolia
    let sky = ModelEntity()
    let sun = DirectionalLight()
    /// The hour and weather to light the world for; the built-in world follows them in its sun and sky's tint.
    var atmosphere = Atmosphere.afternoon
    var litAtmosphere: Atmosphere?
    private var tiles: [StreamKey: Entity] = [:]
    private var lamps: [StreamKey: [SIMD3<Float>]] = [:]
    private var grass: [GrassKey: Entity] = [:]
    private var building: Set<StreamKey> = []
    private var buildingGrass: Set<GrassKey> = []
    private var cameraOffset: SIMD3<Float>?
    private var crank: Float = 0
    private var shakeClock: Float = 0
    private var posture = SaddlePosture()
    private var lean = CorneringLean()

    static let maxBuilds = 4

    /// `look` dresses the rider from their Garage; without one they ride in the standard kit.
    init(look: RiderLook? = nil) {
        avatar = RiderAvatar(kit: look.map(RiderAvatar.Kit.init(look:)) ?? RiderAvatar.Kit())
        effects = WeatherEffects(material: materials.rain)
        camera.camera.fieldOfViewInDegrees = 56
        camera.camera.near = 0.15
        camera.camera.far = 40_000
        sun.light.intensity = Self.sunLux
        sun.light.color = .init(Theme.World.sun)
        sun.shadow = DirectionalLightComponent.Shadow(shadowProjection: .automatic(maximumDistance: 32), depthBias: 3)
        sun.look(at: .zero, from: WorldMaterials.sunDirection * 100, relativeTo: nil)
        if let dome = WorldMesh.skyDome(radius: 30_000).resource(named: "sky") {
            sky.model = ModelComponent(mesh: dome, materials: [UnlitMaterial(color: .init(Theme.World.sky))])
        }
        sky.components.set(DynamicLightShadowComponent(castsShadow: false))
        root.addChild(sky)
        root.addChild(sun)
        root.addChild(camera)
        root.addChild(avatar.root)
        root.addChild(pack.root)
        root.addChild(nameTags.root)
        root.addChild(sea())
        root.addChild(effects.root)
        paintSky()
    }

    private func sea() -> Entity {
        var mesh = WorldMesh()
        let r: Float = 40_000
        let ids = [SIMD3(-r, 0, -r), SIMD3(r, 0, -r), SIMD3(r, 0, r), SIMD3(-r, 0, r)].map { mesh.vertex($0, [0, 1, 0]) }
        mesh.triangle(ids[0], ids[2], ids[1])
        mesh.triangle(ids[0], ids[3], ids[2])
        let entity = ModelEntity()
        if let resource = mesh.resource(named: "sea") { entity.model = ModelComponent(mesh: resource, materials: [materials.water]) }
        entity.position.y = Float(IslandTerrain.seaLevel)
        entity.components.set(DynamicLightShadowComponent(castsShadow: false))
        return entity
    }

    /// The sky's image is painted off the main actor, then becomes the dome's texture and the scene's light; painted
    /// again when the clouds, fog or sun have moved enough to see (`relight`).
    func paintSky() {
        let weather = skyWeather
        paintedSky = weather
        Task.detached(priority: .userInitiated) {
            guard let image = SkyPainter.image(width: 1536, height: 768, sun: weather.sun,
                                               clouds: weather.clouds, fog: weather.fog) else { return }
            // An older painting finishing late doesn't replace a newer one.
            await MainActor.run { [weak self] in
                if self?.paintedSky == weather { self?.applySky(image) }
            }
        }
    }

    /// The sky for the atmosphere now, at once, for stills.
    func skyImage(width: Int, height: Int) -> CGImage? {
        let weather = skyWeather
        paintedSky = weather
        return SkyPainter.image(width: width, height: height, sun: weather.sun,
                                clouds: weather.clouds, fog: weather.fog)
    }

    func applySky(_ image: CGImage) {
        if let texture = try? TextureResource(image: image, options: .init(semantic: .color)) {
            // Painted already tone mapped as Zephyr World's sky, so shown as it is.
            var material = UnlitMaterial(applyPostProcessToneMap: false)
            material.color = .init(tint: .white, texture: .init(texture))
            sky.model?.materials = [material]
            skyMaterial = material
        }
        environment = try? EnvironmentResource(equirectangular: image)
        guard let environment else { return }
        // The sky fills the shade at about a third of its full strength, so the low sun's shadows read as in late light.
        root.components.set(ImageBasedLightComponent(source: .single(environment), intensityExponent: Self.skyLight))
        root.components.set(ImageBasedLightReceiverComponent(imageBasedLight: root))
        // A sky painted after the atmosphere was set takes its tint and dimming now.
        litAtmosphere = nil
        relight()
    }

    /// The sun's and the sky's light, set so the day reads as bright and as cool as Zephyr World's under its AgX.
    static let sunLux: Float = 20_000
    static let skyLight: Float = -0.2
    /// The moon's light, kept where round 2's phone-friendly night set it.
    static let moonLux: Float = 9000
    var skyMaterial: UnlitMaterial?
    var paintedSky: SkyWeather?

    /// Moves everything to the rider's place on the road and the group round them; `dt` smooths the camera. Without a
    /// group (a still) the riders stand at their starting places.
    func update(route: Route, distance: Double, cadence: Double, speed: Double, power: Double? = nil, group: GroupRide? = nil,
                dt: Float) {
        let group = group ?? pack.stillGroup(route: route, distance: distance)
        let here = route.position(at: distance)
        stream(around: here.x, here.y)
        relight()

        let forward = SIMD3(Float(cos(here.heading)), 0, Float(-sin(here.heading)))
        let right = SIMD3(Float(sin(here.heading)), 0, Float(cos(here.heading)))
        let ahead = route.position(at: distance + 2.5)
        let lane = Float(group.you.lane - route.laneShift(at: distance))
        let aheadRight = SIMD3(Float(sin(ahead.heading)), 0, Float(cos(ahead.heading)))
        let position = SIMD3(Float(here.x), Float(here.elevationM) + 0.08, Float(-here.y)) + right * lane
        let target = SIMD3(Float(ahead.x), Float(ahead.elevationM) + 0.08, Float(-ahead.y)) + aheadRight * lane
        // Rough roads buzz the bike and the camera a few millimetres, harder the rougher and the faster.
        shakeClock += dt
        let shake = Self.shake(route.surface(at: distance), speed: speed, time: shakeClock)
        avatar.root.look(at: target + shake * 0.5, from: position + shake, relativeTo: nil)
        lean.update(speed: speed, curvature: route.curvature(at: distance), dt: Double(dt))
        avatar.lean(lean.angle)
        crank += Float(cadence / 60 * 2 * .pi) * dt
        avatar.pedal(crank: crank, speed: Float(speed), dt: dt, standing: Float(posture.standing), sprint: Float(posture.sprint))
        let grade = route.smoothedGrade(at: distance, ahead: 30)
        posture.update(grade: grade, cadence: cadence, power: power, ftp: ftp, dt: Double(dt))
        pack.update(route: route, group: group, dt: dt)
        self.group = group

        let up = SIMD3<Float>(0, 1, 0)
        let goal: SIMD3<Float>, look: SIMD3<Float>
        switch cameraMode {
        case .chase:
            // Close behind, just over the helmet, looking down the road past the rider's shoulder.
            goal = position - forward * 3.0 + up * 1.75 - right * 0.45
            look = position + forward * 6 + up * 0.3
        case .high:
            goal = position - forward * 16 + up * 10
            look = position + forward * 12
        case .side:
            goal = position + right * 3.6 + up * 1.2 + forward * 0.8
            look = position + up * 0.85
        }
        // Eased relative to the rider, so it swings through bends without trailing further back the faster they ride.
        let smoothing = 1 - exp(-dt * 4)
        let offset = goal - position
        let eased = cameraOffset.map { $0 + (offset - $0) * smoothing } ?? offset
        cameraOffset = eased
        var current = position + eased
        // Never under the hillside beside a climb.
        current.y = max(current.y, Float(map.height(x: Double(current.x), y: Double(-current.z))) + 0.7)
        camera.look(at: look + shake * 0.6, from: current + shake * 1.4, relativeTo: nil)
        pack.fade(from: current + shake * 1.4)
        // Zephyr World draws its own; the built-in world's are only built while it's the one on screen.
        if root.isEnabled {
            nameTags.update(group: group, avatars: pack.riders.map(\.avatar), camera: camera.transformMatrix(relativeTo: nil),
                            shown: showsNameTags, dt: dt)
        }
        sky.position = current
        sun.position = position
        effects.update(camera: current, forward: forward, lamps: lamps.values.flatMap { $0 }, rider: avatar.root)
        for rider in riders { rider.light(effects.lights) }
    }

    // MARK: - Streaming

    private func stream(around x: Double, _ y: Double) {
        let wanted = StreamKey.grouping(TileKey.wanted(around: x, y))
        let missing = wanted.subtracting(tiles.keys).subtracting(building)
            .sorted { ($0.level, distance($0, x, y)) < ($1.level, distance($1, x, y)) }
        for key in missing.prefix(max(0, Self.maxBuilds - building.count)) {
            building.insert(key)
            Task.detached(priority: key.level == 0 ? .userInitiated : .utility) {
                let built = await BuiltTile.make(TerrainTiles.build(key))
                await MainActor.run { [weak self] in self?.install(built, as: key) }
            }
        }
        // Old tiles stay until their level's replacements are in, so the ground never opens up.
        for key in tiles.keys where !wanted.contains(key) && !building.contains(where: { $0.level == key.level }) {
            tiles[key]?.removeFromParent()
            tiles[key] = nil
            lamps[key] = nil
        }

        let wantedGrass = GrassKey.wanted(around: x, y)
        for key in wantedGrass.subtracting(grass.keys).subtracting(buildingGrass) where buildingGrass.count < 2 {
            buildingGrass.insert(key)
            Task.detached(priority: .utility) {
                let resource = await Grass.build(key).makeResource(named: "grass")
                await MainActor.run { [weak self] in self?.installGrass(key, resource) }
            }
        }
        for key in grass.keys where !wantedGrass.contains(key) {
            grass[key]?.removeFromParent()
            grass[key] = nil
        }
    }

    private func distance(_ key: StreamKey, _ x: Double, _ y: Double) -> Double {
        hypot(key.center.x - x, key.center.y - y)
    }

    func install(_ geometry: TileGeometry, as key: StreamKey? = nil) {
        install(BuiltTile(geometry), as: key ?? StreamKey(level: geometry.key.level, tiles: [geometry.key]))
    }

    func install(_ built: BuiltTile, as key: StreamKey) {
        building.remove(key)
        let entity = Entity()
        for (mesh, casts) in [(built.ground, false), (built.scenery, built.key.level == 0)] {
            guard let mesh else { continue }
            let model = ModelEntity(mesh: mesh.resource, materials: mesh.parts.map(materials.material(for:)))
            if !casts { model.components.set(DynamicLightShadowComponent(castsShadow: false)) }
            entity.addChild(model)
        }
        root.addChild(entity)
        tiles[key]?.removeFromParent()
        tiles[key] = entity
        lamps[key] = built.lamps.isEmpty ? nil : built.lamps
    }

    func installGrass(_ key: GrassKey, _ resource: MeshResource?) {
        buildingGrass.remove(key)
        guard let resource else { return }
        let model = ModelEntity(mesh: resource, materials: [materials.grass])
        model.components.set(DynamicLightShadowComponent(castsShadow: false))
        root.addChild(model)
        grass[key]?.removeFromParent()
        grass[key] = model
    }

    /// Everything round a point built at once, for previews and snapshots that render a single frame.
    func loadImmediately(around x: Double, _ y: Double, levels: ClosedRange<Int> = 0...3) {
        for key in StreamKey.grouping(TileKey.wanted(around: x, y)) where levels.contains(key.level) && tiles[key] == nil {
            install(TerrainTiles.build(key), as: key)
        }
        for key in GrassKey.wanted(around: x, y) where grass[key] == nil {
            installGrass(key, Grass.build(key).resource(named: "grass"))
        }
    }

    /// You first, then the pack.
    var riders: [RiderAvatar] { [avatar] + pack.riders.map(\.avatar) }

    /// The bots' names and w/kg for Zephyr World, by their place in `riders`.
    var linkTags: [WorldLink.Tag] {
        guard let group else { return [] }
        return group.bots.enumerated().map { k, bot in WorldLink.Tag(index: k + 1, name: bot.name, wattsPerKg: bot.wattsPerKg) }
    }

    /// The camera and riders as Zephyr World draws them.
    var linkFrame: WorldLink.Frame {
        WorldLink.Frame(camera: camera.transformMatrix(relativeTo: nil), fieldOfView: camera.camera.fieldOfViewInDegrees,
                        riders: riders.map(\.linkPieces),
                        standing: [Float(posture.standing)] + pack.riders.map { Float($0.posture.standing) },
                        sprint: [Float(posture.sprint)] + pack.riders.map { Float($0.posture.sprint) })
    }

    /// A vertical jitter for the surface: up to 6 mm on cobbles at 30 km/h, scaled like its road feel, from sines at
    /// 17–31 Hz that never line up into a visible rhythm.
    static func shake(_ surface: RoadSurface, speed: Double, time: Float) -> SIMD3<Float> {
        let strength = Float(RoadFeel.on(surface, speed: speed).intensity) / 55
        guard strength > 0 else { return .zero }
        let buzz = sin(time * 2 * .pi * 17) * 0.5 + sin(time * 2 * .pi * 23.7 + 1.3) * 0.3 + sin(time * 2 * .pi * 31.1 + 2.1) * 0.2
        return SIMD3(0, buzz * 0.006 * strength, 0)
    }

    func cycleCamera() {
        let all = CameraMode.allCases
        cameraMode = all[(all.firstIndex(of: cameraMode)! + 1) % all.count]
    }
}
