// Ride/World/WeatherEffects.swift
// Zephyr
//
// The built-in world's night and rain, after Zephyr World's atmosphere.gd: the street lamps nearest the camera cast
// light, each rider's front light throws a beam down the road and a red rear light glows, and rain falls round the
// camera. Sized for a phone: a handful of lights and one draw call of rain.

import RealityKit
import simd
import SwiftUI
import ZephyrKit

@MainActor
final class WeatherEffects {
    let root = Entity()
    private let rain = ModelEntity()
    /// Stars on a dome round the camera, fading in as the sky darkens and clears.
    private let stars = ModelEntity()
    private(set) var starlight: Float = 0
    private var lampPool: [PointLight] = []
    private let headlight = SpotLight()
    private(set) var lights: Float = 0
    private(set) var raining: Float = 0
    private var wind: Float = 0

    /// Street lamps lit at once; the rest only glow. RealityKit on iOS draws up to 8 dynamic lights with the sun.
    static let lampLights = 6
    static let lampReach: Float = 140
    /// Where the front light sits on the bike and how far it reaches, as Zephyr World's.
    static let headlightPosition = SIMD3<Float>(0, 0.98, -0.78)

    init(material: any RealityKit.Material) {
        for _ in 0..<Self.lampLights {
            let lamp = PointLight()
            lamp.light.color = .init(Theme.World.lamp)
            lamp.light.attenuationRadius = 18
            lamp.light.intensity = 0
            lamp.isEnabled = false
            root.addChild(lamp)
            lampPool.append(lamp)
        }
        headlight.light.color = .init(Theme.World.headlight)
        headlight.light.attenuationRadius = 32
        headlight.light.innerAngleInDegrees = 14
        headlight.light.outerAngleInDegrees = 30
        headlight.isEnabled = false
        if let mesh = Self.curtain().resource(named: "rain") {
            rain.model = ModelComponent(mesh: mesh, materials: [material])
        }
        rain.components.set(DynamicLightShadowComponent(castsShadow: false))
        rain.isEnabled = false
        root.addChild(rain)
        if let mesh = Self.starField().resource(named: "stars") {
            stars.model = ModelComponent(mesh: mesh, materials: [UnlitMaterial(color: .init(Theme.World.star))])
        }
        stars.components.set(DynamicLightShadowComponent(castsShadow: false))
        stars.isEnabled = false
        root.addChild(stars)
    }

    /// Shows the stars at `amount` (0 by day or under cloud, 1 on a clear night).
    func showStars(_ amount: Float) {
        guard abs(amount - starlight) > 0.01 || (amount == 0) != (starlight == 0) else { return }
        starlight = amount
        stars.isEnabled = amount > 0.02
        var material = UnlitMaterial(color: .init(Theme.World.star))
        material.blending = .transparent(opacity: .init(floatLiteral: amount))
        stars.model?.materials = [material]
    }

    /// 1500 small squares facing the camera from 20 km, inside the sky dome, above the horizon's haze.
    static func starField() -> WorldMesh {
        var mesh = WorldMesh()
        var rng = SeededRandom(seed: 0x57A25)
        for _ in 0..<1500 {
            let lon = Float.random(in: 0..<(2 * .pi), using: &rng), sinLat = Float.random(in: 0.06..<1, using: &rng)
            let lat = asin(sinLat)
            let dir = SIMD3(cos(lon) * cos(lat), sinLat, sin(lon) * cos(lat))
            // Most stars faint and small, a few bright.
            let size = 20_000 * 0.0007 * (Float.random(in: 0..<1, using: &rng) < 0.08 ? 2.2 : Float.random(in: 0.7...1.3, using: &rng))
            let right = simd_normalize(simd_cross(dir, [0, 1, 0])) * size, up = simd_normalize(simd_cross(right, dir)) * size
            let c = dir * 20_000
            let ids = [c - right - up, c + right - up, c + right + up, c - right + up].map { mesh.vertex($0, -dir) }
            mesh.triangle(ids[0], ids[1], ids[2])
            mesh.triangle(ids[0], ids[2], ids[3])
        }
        return mesh
    }

    /// Takes the hour's lamps (0 by day, 1 at night), the rain and the wind (0–1).
    func apply(_ air: AirAndWeather) {
        lights = air.weather.z
        raining = air.falling.x
        if wind != air.falling.y, var material = rain.model?.materials.first as? CustomMaterial {
            material.custom.value = SIMD4(air.falling.y, 0, 0, 0)
            rain.model?.materials = [material]
        }
        wind = air.falling.y
        rain.isEnabled = raining > 0.03
    }

    /// Follows the camera: rain round it, the lamps nearest it lit, and the rider's own front light on.
    func update(camera: SIMD3<Float>, forward: SIMD3<Float>, lamps: [SIMD3<Float>], rider: Entity) {
        rain.position = camera + forward * 6 - [0, 4, 0]
        stars.position = camera
        let lit = lights > 0.01
        var near: [(Float, SIMD3<Float>)] = []
        if lit {
            let reach = Self.lampReach * Self.lampReach
            near = lamps.map { (simd_distance_squared($0, camera), $0) }.filter { $0.0 < reach }
            near.sort { $0.0 < $1.0 }
        }
        for (k, lamp) in lampPool.enumerated() {
            lamp.isEnabled = k < near.count
            guard lamp.isEnabled else { continue }
            lamp.position = near[k].1 - [0, 0.25, 0]
            lamp.light.intensity = 150_000 * lights
        }
        if headlight.parent !== rider { rider.addChild(headlight) }
        headlight.isEnabled = lights > 0.05
        headlight.light.intensity = 600_000 * lights
        headlight.position = Self.headlightPosition
        headlight.orientation = simd_quatf(angle: -9 * .pi / 180, axis: [1, 0, 0])
    }

    /// 1,200 streaks in a 24 m box, each two crossed cards, falling in the shader (World.metal's rainFall). Two
    /// zero-area triangles stretch the bounds over the whole fall so the curtain isn't culled above the camera.
    nonisolated static func curtain(streaks: Int = 1200) -> WorldMesh {
        var mesh = WorldMesh()
        var rng = SeededRandom(seed: 7)
        let length: Float = 0.55, width: Float = 0.012
        for k in 0..<streaks {
            let x = Float.random(in: -12...12, using: &rng), z = Float.random(in: -12...12, using: &rng)
            let packed = Float(k % 997) * 2
            for across in [SIMD3<Float>(width, 0, 0), SIMD3<Float>(0, 0, width)] {
                let top = SIMD3(x, 16 + length, z), bottom = SIMD3(x, 16, z)
                let a = mesh.vertex(top - across, [0, 0, 1], [0, packed])
                let b = mesh.vertex(top + across, [0, 0, 1], [1, packed])
                let c = mesh.vertex(bottom + across, [0, 0, 1], [1, packed + 1])
                let d = mesh.vertex(bottom - across, [0, 0, 1], [0, packed + 1])
                mesh.triangle(a, b, c)
                mesh.triangle(a, c, d)
            }
        }
        for corner in [SIMD3<Float>(-12, 0, -12), SIMD3<Float>(12, 17, 12)] {
            let v = mesh.vertex(corner, [0, 1, 0], [0, 0])
            mesh.triangle(v, v, v)
        }
        return mesh
    }
}
