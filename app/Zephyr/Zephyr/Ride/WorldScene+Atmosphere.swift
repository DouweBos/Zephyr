// Ride/WorldScene+Atmosphere.swift
// Zephyr
//
// The built-in world's light through the day and the weather: the sun (or moon) moves, warms, dims and softens, and
// the painted sky's dome takes the hour's and the clouds' tint; the air, fog, wet ground, lamps and rain follow
// (AirAndWeather, WeatherEffects).

import RealityKit
import simd
import SwiftUI
import ZephyrKit

extension WorldScene {
    /// Relights when the atmosphere has moved enough to see: the sun a quarter of a degree, or the weather a step.
    func relight() {
        if let lit = litAtmosphere, !Self.differs(lit, atmosphere) { return }
        litAtmosphere = atmosphere
        if let painted = paintedSky, painted.differs(from: skyWeather) { paintSky() }
        let key = atmosphere.keyLight
        let d = key.position.direction
        let toward = SIMD3(Float(d.x), Float(max(d.y, 0.02)), Float(d.z))
        sun.look(at: .zero, from: simd_normalize(toward) * 100, relativeTo: nil)
        sun.light.intensity = Float(9_000 * key.strength)
        sun.light.color = .init(Self.keyColour(atmosphere))
        let air = AirAndWeather(atmosphere, air: Self.air(atmosphere))
        materials.apply(air)
        effects.apply(air)
        let dark = Float(max(0, min(1, (0.25 - atmosphere.daylight) / 0.2)))
        effects.showStars(dark * Float(max(0, 1 - atmosphere.weather.clouds * 1.4 - atmosphere.weather.fog * 2)))
        if var material = skyMaterial {
            material.color.tint = .init(Self.skyTint(atmosphere))
            sky.model?.materials = [material]
        }
        if environment != nil {
            // The sky still lights the land for a while after sunset, with no sun to cast shadows; at night it stays a
            // stop above Zephyr World's night exposure, so the moonlit land reads round the lamps on a phone's screen.
            let d = atmosphere.daylight
            let twilight = 4 * d * (1 - d)
            let dim = Float(log2(max(0.2, d * (1 - 0.3 * atmosphere.weather.clouds))) + 1.2 * twilight)
            root.components[ImageBasedLightComponent.self]?.intensityExponent = Self.skyLight + dim
        }
    }

    static func differs(_ a: Atmosphere, _ b: Atmosphere) -> Bool {
        abs(a.sun.elevation - b.sun.elevation) > 0.004 || abs(a.sun.azimuth - b.sun.azimuth) > 0.004
            || abs(a.weather.clouds - b.weather.clouds) > 0.02 || abs(a.weather.fog - b.weather.fog) > 0.02
            || abs(a.weather.rain - b.weather.rain) > 0.02 || abs(a.wetness - b.wetness) > 0.02
            || abs(a.weather.windSpeed - b.weather.windSpeed) > 0.5
    }

    /// What the sky's image is painted for: the clouds, the fog and where the sun stands.
    struct SkyWeather: Equatable, Sendable {
        var clouds: Float
        var fog: Float
        var sun: SIMD3<Float>

        func differs(from other: SkyWeather) -> Bool {
            abs(clouds - other.clouds) > 0.08 || abs(fog - other.fog) > 0.08 || simd_dot(sun, other.sun) < 0.9994
        }
    }

    var skyWeather: SkyWeather {
        let d = atmosphere.sun.direction
        return SkyWeather(clouds: Float(atmosphere.weather.clouds), fog: Float(atmosphere.weather.fog),
                          sun: simd_normalize(SIMD3(Float(d.x), Float(d.y), Float(d.z))))
    }

    /// The horizon's colour now: the painted haze under the sky's tint, which distant land and fog fade into.
    static func air(_ a: Atmosphere) -> SIMD3<Float> {
        let haze = Theme.World.paint(.haze).resolve(in: EnvironmentValues())
        let tint = skyTint(a).resolve(in: EnvironmentValues())
        return SIMD3(haze.red * tint.red, haze.green * tint.green, haze.blue * tint.blue)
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
