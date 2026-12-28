// Ride/World/AirAndWeather.swift
// Zephyr
//
// What every World.metal surface reads of the hour and the weather, packed into the palette's last texels: the air
// distant land fades into, how thick it is, wet ground, the lamps and the rain.

import simd
import ZephyrKit

nonisolated struct AirAndWeather: Equatable, Sendable {
    /// The horizon's colour (sRGB), matching the sky dome's tint.
    var air: SIMD3<Float>
    /// x: extra fog density as a share of `fogRange`, y: wetness, z: the lamps (0 by day, 1 at night).
    var weather: SIMD3<Float>
    /// x: rain falling, y: wind strength (0–1 of 12 m/s).
    var falling: SIMD3<Float>

    /// Fog on top of the clear day's haze at its thickest, per metre; Zephyr World's runs to about the same.
    static let fogRange: Float = 0.0045

    static let clear = AirAndWeather(air: SIMD3(0.78, 0.84, 0.9), weather: .zero, falling: .zero)

    init(air: SIMD3<Float>, weather: SIMD3<Float>, falling: SIMD3<Float>) {
        self.air = air
        self.weather = weather
        self.falling = falling
    }

    /// `air` is the horizon's colour the sky is tinted to now.
    init(_ atmosphere: Atmosphere, air: SIMD3<Float>) {
        let w = atmosphere.weather
        let fog = Float(0.004 * w.fog + 0.0009 * w.rain) / Self.fogRange
        self.init(air: air,
                  weather: SIMD3(min(1, fog), Float(atmosphere.wetness), Float(atmosphere.lights)),
                  falling: SIMD3(Float(w.rain), Float(min(1, w.windSpeed / 12)), 0))
    }

    /// Linear to the sRGB curve, so a value sampled from the sRGB palette comes back as written.
    static func encode(_ linear: Float) -> Float {
        let v = max(0, min(1, linear))
        return v <= 0.0031308 ? v * 12.92 : 1.055 * pow(v, 1 / 2.4) - 0.055
    }
}
