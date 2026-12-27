// Ride/WorldScene+Atmosphere.swift
// Zephyr
//
// The built-in world's light through the day and the weather: the sun (or moon) moves, warms, dims and softens, and
// the painted sky's dome takes the hour's and the clouds' tint. Zephyr World draws the full sky, rain and lamps.

import RealityKit
import simd
import SwiftUI
import ZephyrKit

extension WorldScene {
    /// Relights when the atmosphere has moved enough to see: the sun a quarter of a degree, or the weather a step.
    func relight() {
        if let lit = litAtmosphere, !Self.differs(lit, atmosphere) { return }
        litAtmosphere = atmosphere
        let key = atmosphere.keyLight
        let d = key.position.direction
        let toward = SIMD3(Float(d.x), Float(max(d.y, 0.02)), Float(d.z))
        sun.look(at: .zero, from: simd_normalize(toward) * 100, relativeTo: nil)
        sun.light.intensity = Float(9_000 * key.strength)
        sun.light.color = .init(Self.keyColour(atmosphere))
        if var material = skyMaterial {
            material.color.tint = .init(Self.skyTint(atmosphere))
            sky.model?.materials = [material]
        }
        if environment != nil {
            // The sky still lights the land for a while after sunset, with no sun to cast shadows.
            let d = atmosphere.daylight
            let twilight = 4 * d * (1 - d)
            let dim = Float(log2(max(0.04, d * (1 - 0.3 * atmosphere.weather.clouds))) + 1.2 * twilight)
            root.components[ImageBasedLightComponent.self]?.intensityExponent = Self.skyLight + dim
        }
    }

    static func differs(_ a: Atmosphere, _ b: Atmosphere) -> Bool {
        abs(a.sun.elevation - b.sun.elevation) > 0.004 || abs(a.sun.azimuth - b.sun.azimuth) > 0.004
            || abs(a.weather.clouds - b.weather.clouds) > 0.02 || abs(a.weather.fog - b.weather.fog) > 0.02
    }

    /// Warm and low near the horizon, the afternoon's gold higher up, grey under cloud, cool from the moon.
    static func keyColour(_ a: Atmosphere) -> Color {
        if a.keyLight.isMoon { return Theme.World.moonlight }
        let low = 1 - min(1, max(0, a.sun.degrees / 15))
        return Theme.World.sun.mix(with: Theme.World.sunLow, by: low).mix(with: Theme.World.overcast, by: a.weather.clouds * 0.7)
    }

    /// The painted afternoon sky multiplied toward dusk's orange, night's blue and the clouds' grey.
    static func skyTint(_ a: Atmosphere) -> Color {
        let dusk = (1 - min(1, abs(a.sun.degrees) / 8)) * a.daylight
        return Color.white.mix(with: Theme.World.sunLow, by: dusk * 0.5)
            .mix(with: Theme.World.overcast, by: a.weather.clouds * 0.8 + a.weather.fog * 0.2)
            .mix(with: Theme.World.nightSky, by: 1 - a.daylight)
    }
}
