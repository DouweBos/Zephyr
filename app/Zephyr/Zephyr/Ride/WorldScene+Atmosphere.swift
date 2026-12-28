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
        sun.light.intensity = (key.isMoon ? Self.moonLux : Self.sunLux) * Float(key.strength)
        sun.light.color = .init(Self.keyColour(atmosphere))
        let air = AirAndWeather(atmosphere, air: Self.air(atmosphere))
        materials.apply(air)
        effects.apply(air)
        let dark = Float(max(0, min(1, (0.25 - atmosphere.daylight) / 0.2)))
        effects.showStars(dark * Float(max(0, 1 - atmosphere.weather.clouds * 1.4 - atmosphere.weather.fog * 2)))
        if var material = skyMaterial {
            material.color.tint = .init(Self.domeTint(atmosphere))
            sky.model?.materials = [material]
        }
        if environment != nil {
            // The sky still lights the land for a while after sunset, with no sun to cast shadows; at night it stays a
            // stop above Zephyr World's night exposure, so the moonlit land reads round the lamps on a phone's screen.
            let d = atmosphere.daylight
            let twilight = 4 * d * (1 - d)
            let dim = Float(log2(max(0.076, d * (1 - 0.3 * atmosphere.weather.clouds))) + 1.2 * twilight)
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

    /// The horizon's colour now: the painted sky's own all round, dimmed with it at night, which distant land and fog
    /// fade into.
    static func air(_ a: Atmosphere) -> SIMD3<Float> {
        let d = a.sun.direction
        let horizon = SkyPainter.horizon(sun: simd_normalize(SIMD3(Float(d.x), Float(d.y), Float(d.z))),
                                         clouds: Float(a.weather.clouds), fog: Float(a.weather.fog))
        let tint = domeTint(a).resolve(in: EnvironmentValues())
        return horizon * SIMD3(tint.red, tint.green, tint.blue)
    }

    /// Zephyr World's sun colour (the air's reddening, white high up and amber low down), grey under cloud, cool from
    /// the moon.
    static func keyColour(_ a: Atmosphere) -> Color {
        if a.keyLight.isMoon { return Theme.World.moonlight }
        let d = a.sun.direction
        let c = SkyAir.sunColour(SIMD3(Float(d.x), Float(d.y), Float(d.z)))
        return Color(.sRGBLinear, red: Double(c.x), green: Double(c.y), blue: Double(c.z))
            .mix(with: Theme.World.overcast, by: a.weather.clouds * 0.7)
    }

    /// The painted sky already carries the hour's air and clouds down to a sun 2° up; night dims it toward its blue.
    static func domeTint(_ a: Atmosphere) -> Color {
        Color.white.mix(with: Theme.World.nightSky, by: 1 - a.daylight)
    }
}
