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
    let avatar = RiderAvatar()
    let pack = Pack()
    let materials = WorldMaterials()
    var cameraMode: CameraMode = .chase
    private(set) var environment: EnvironmentResource?

    private let map = WorldMap.aeolia
    private let sky = ModelEntity()
    private let sun = DirectionalLight()
    private var tiles: [TileKey: Entity] = [:]
    private var grass: [GrassKey: Entity] = [:]
    private var building: Set<TileKey> = []
    private var buildingGrass: Set<GrassKey> = []
    private var cameraPosition: SIMD3<Float>?
    private var crank: Float = 0

    /// Metres right of the road's centre line: the middle of the cycle lane.
    static let laneOffset = 3.75
    static let maxBuilds = 4

    init() {
        camera.camera.fieldOfViewInDegrees = 56
        camera.camera.near = 0.15
        camera.camera.far = 40_000
        sun.light.intensity = 9000
        sun.light.color = .init(Theme.World.sun)
        sun.shadow = DirectionalLightComponent.Shadow(shadowProjection: .automatic(maximumDistance: 60), depthBias: 1.2)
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
        root.addChild(sea())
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

    /// The sky's image is painted off the main actor, then becomes the dome's texture and the scene's light.
    private func paintSky() {
        let palette = SkyPainter.palette, sun = WorldMaterials.sunDirection
        Task.detached(priority: .userInitiated) {
            guard let image = SkyPainter.image(width: 1536, height: 768, palette: palette, sun: sun) else { return }
            await MainActor.run { [weak self] in self?.applySky(image) }
        }
    }

    func applySky(_ image: CGImage) {
        if let texture = try? TextureResource(image: image, options: .init(semantic: .color)) {
            var material = UnlitMaterial()
            material.color = .init(tint: .white, texture: .init(texture))
            sky.model?.materials = [material]
        }
        environment = try? EnvironmentResource(equirectangular: image)
        guard let environment else { return }
        // The sky fills the shade at about a third of its full strength, so the low sun's shadows read as in late light.
        root.components.set(ImageBasedLightComponent(source: .single(environment), intensityExponent: Self.skyLight))
        root.components.set(ImageBasedLightReceiverComponent(imageBasedLight: root))
    }

    static let skyLight: Float = -1.1

    /// Moves everything to the rider's place on the road; `dt` smooths the camera.
    func update(route: Route, distance: Double, cadence: Double, speed: Double, dt: Float) {
        let here = route.position(at: distance)
        stream(around: here.x, here.y)

        let forward = SIMD3(Float(cos(here.heading)), 0, Float(-sin(here.heading)))
        let right = SIMD3(Float(sin(here.heading)), 0, Float(cos(here.heading)))
        let ahead = route.position(at: distance + 2.5)
        let lane = right * Float(Self.laneOffset)
        let position = SIMD3(Float(here.x), Float(here.elevationM) + 0.08, Float(-here.y)) + lane
        let target = SIMD3(Float(ahead.x), Float(ahead.elevationM) + 0.08, Float(-ahead.y)) + lane
        avatar.root.look(at: target, from: position, relativeTo: nil)
        crank += Float(cadence / 60 * 2 * .pi) * dt
        avatar.pedal(crank: crank, speed: Float(speed), dt: dt)
        pack.update(route: route, distance: distance, cadence: cadence, speed: speed, dt: dt)

        let up = SIMD3<Float>(0, 1, 0)
        let goal: SIMD3<Float>, look: SIMD3<Float>
        switch cameraMode {
        case .chase:
            // Close behind and a little above, looking down the road past the rider's shoulder.
            goal = position - forward * 3.9 + up * 2.0 - right * 0.8
            look = position + forward * 7 + up * 0.55
        case .high:
            goal = position - forward * 16 + up * 10
            look = position + forward * 12
        case .side:
            goal = position + right * 3.6 + up * 1.2 + forward * 0.8
            look = position + up * 0.85
        }
        let smoothing = 1 - exp(-dt * 4)
        var current = cameraPosition.map { $0 + (goal - $0) * smoothing } ?? goal
        // Never under the hillside beside a climb.
        current.y = max(current.y, Float(map.height(x: Double(current.x), y: Double(-current.z))) + 0.7)
        cameraPosition = current
        camera.look(at: look, from: current, relativeTo: nil)
        sky.position = current
        sun.position = position
    }

    // MARK: - Streaming

    private func stream(around x: Double, _ y: Double) {
        let wanted = TileKey.wanted(around: x, y)
        let missing = wanted.subtracting(tiles.keys).subtracting(building)
            .sorted { ($0.level, distance($0, x, y)) < ($1.level, distance($1, x, y)) }
        for key in missing.prefix(max(0, Self.maxBuilds - building.count)) {
            building.insert(key)
            Task.detached(priority: key.level == 0 ? .userInitiated : .utility) {
                let geometry = TerrainTiles.build(key)
                await MainActor.run { [weak self] in self?.install(geometry) }
            }
        }
        // Old tiles stay until their replacements are in, so the ground never opens up.
        if building.isEmpty {
            for key in tiles.keys where !wanted.contains(key) {
                tiles[key]?.removeFromParent()
                tiles[key] = nil
            }
        }

        let wantedGrass = GrassKey.wanted(around: x, y)
        for key in wantedGrass.subtracting(grass.keys).subtracting(buildingGrass) where buildingGrass.count < 2 {
            buildingGrass.insert(key)
            Task.detached(priority: .utility) {
                let mesh = Grass.build(key)
                await MainActor.run { [weak self] in self?.installGrass(key, mesh) }
            }
        }
        for key in grass.keys where !wantedGrass.contains(key) {
            grass[key]?.removeFromParent()
            grass[key] = nil
        }
    }

    private func distance(_ key: TileKey, _ x: Double, _ y: Double) -> Double {
        hypot(key.center.x - x, key.center.y - y)
    }

    func install(_ geometry: TileGeometry) {
        building.remove(geometry.key)
        let entity = Entity()
        let casts = geometry.key.level == 0
        struct Part {
            let mesh: WorldMesh, material: any RealityKit.Material, castsShadow: Bool
            init(_ mesh: WorldMesh, _ material: any RealityKit.Material, _ castsShadow: Bool) {
                self.mesh = mesh
                self.material = material
                self.castsShadow = castsShadow
            }
        }
        let parts: [Part] = [
            Part(geometry.terrain, materials.terrain, false), Part(geometry.road, materials.road, false),
            Part(geometry.scenery.foliage, materials.foliage, casts), Part(geometry.scenery.leaves, materials.leaves, casts),
            Part(geometry.scenery.needles, materials.needles, casts), Part(geometry.scenery.conifer, materials.conifer, casts),
            Part(geometry.scenery.trunk, materials.trunk, casts), Part(geometry.scenery.rock, materials.rock, casts),
            Part(geometry.scenery.wall, materials.wall, casts), Part(geometry.scenery.roof, materials.roof, casts)
        ]
        for part in parts {
            guard let resource = part.mesh.resource(named: "tile") else { continue }
            let model = ModelEntity(mesh: resource, materials: [part.material])
            if !part.castsShadow { model.components.set(DynamicLightShadowComponent(castsShadow: false)) }
            entity.addChild(model)
        }
        root.addChild(entity)
        tiles[geometry.key]?.removeFromParent()
        tiles[geometry.key] = entity
    }

    func installGrass(_ key: GrassKey, _ mesh: WorldMesh) {
        buildingGrass.remove(key)
        guard let resource = mesh.resource(named: "grass") else { return }
        let model = ModelEntity(mesh: resource, materials: [materials.grass])
        model.components.set(DynamicLightShadowComponent(castsShadow: false))
        root.addChild(model)
        grass[key]?.removeFromParent()
        grass[key] = model
    }

    /// Everything round a point built at once, for previews and snapshots that render a single frame.
    func loadImmediately(around x: Double, _ y: Double, levels: ClosedRange<Int> = 0...3) {
        for key in TileKey.wanted(around: x, y) where levels.contains(key.level) && tiles[key] == nil {
            install(TerrainTiles.build(key))
        }
        for key in GrassKey.wanted(around: x, y) where grass[key] == nil { installGrass(key, Grass.build(key)) }
    }

    func cycleCamera() {
        let all = CameraMode.allCases
        cameraMode = all[(all.firstIndex(of: cameraMode)! + 1) % all.count]
    }
}
