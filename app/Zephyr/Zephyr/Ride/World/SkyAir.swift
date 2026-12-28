// Ride/World/SkyAir.swift
// Zephyr
//
// Zephyr World's air (world/scripts/sky_light.gd) on the CPU: sunlight scattered by air, haze and ozone, so the
// built-in world's sky, its clouds' light and its sun's colour agree with Zephyr World's. Directions are y up.

import Foundation
import simd

nonisolated enum SkyAir {
    static let earth: Float = 6_360e3
    static let airTop: Float = 6_460e3
    static let eyeHeight: Float = 200
    /// The sun's illuminance in the world's light units.
    static let sunE: Float = 20
    private static let multi = SIMD3<Float>(0.45, 0.75, 1.12)
    private static let rayleigh = SIMD3<Float>(5.802e-6, 13.558e-6, 33.1e-6)
    private static let mieScatter: Float = 3.996e-6
    private static let mieExtinct: Float = 4.44e-6
    private static let ozone = SIMD3<Float>(0.650e-6, 1.881e-6, 0.085e-6)

    private static func far(_ origin: SIMD3<Float>, _ d: SIMD3<Float>, _ r: Float) -> Float {
        let b = simd_dot(origin, d), c = simd_dot(origin, origin) - r * r
        return -b + sqrt(max(b * b - c, 0))
    }

    private static func density(_ h: Float) -> SIMD3<Float> {
        SIMD3(exp(-h / 8000), exp(-h / 1200), max(0, 1 - abs(h - 25_000) / 15_000))
    }

    private static func extinction(_ d: SIMD3<Float>) -> SIMD3<Float> { rayleigh * d.x + SIMD3(repeating: mieExtinct * d.y) + ozone * d.z }

    private static func exp3(_ v: SIMD3<Float>) -> SIMD3<Float> { SIMD3(exp(-v.x), exp(-v.y), exp(-v.z)) }

    private static func depthToSun(_ p: SIMD3<Float>, _ s: SIMD3<Float>) -> SIMD3<Float> {
        let r = simd_length(p)
        let horizon = -sqrt(max(1 - earth * earth / (r * r), 0))
        let lit = smoothstep(horizon - 0.006, horizon + 0.006, simd_dot(p / r, s))
        guard lit > 0 else { return SIMD3(repeating: 1e3) }
        let dt = far(p, s, airTop) / 6
        var sum = SIMD3<Float>.zero
        for i in 0..<6 { sum += density(simd_length(p + s * dt * (Float(i) + 0.5)) - earth) }
        return extinction(sum * dt) - SIMD3(repeating: log(lit))
    }

    /// Sunlight left at height `h` from a sun at `s`, of unit illuminance.
    static func transmittance(_ h: Float, _ s: SIMD3<Float>) -> SIMD3<Float> {
        exp3(depthToSun(SIMD3(0, earth + h, 0), simd_normalize(s)))
    }

    /// The sky's radiance along `v` for a sun at `s`, in the world's light units.
    static func radiance(_ v: SIMD3<Float>, _ sun: SIMD3<Float>) -> SIMD3<Float> {
        let s = simd_normalize(sun)
        let eye = SIMD3<Float>(0, earth + eyeHeight, 0)
        let length = min(far(eye, v, airTop), 400e3)
        let c = simd_dot(v, s)
        let phaseR = 0.0596831 * (1 + c * c)
        let g: Float = 0.8
        let phaseM = 0.1193662 * (1 - g * g) * (1 + c * c) / ((2 + g * g) * pow(1 + g * g - 2 * g * c, 1.5))
        var optical = SIMD3<Float>.zero, single = SIMD3<Float>.zero, multiple = SIMD3<Float>.zero
        for i in 0..<16 {
            let f = (Float(i) + 0.5) / 16
            let dt = length * 2 * f / 16
            let p = eye + v * length * f * f
            let d = density(simd_length(p) - earth)
            let ext = extinction(d) * dt
            let light = exp3(depthToSun(p, s))
            let seen = exp3(optical + ext * 0.5) * dt
            optical += ext
            let scatterR = rayleigh * d.x, scatterM = mieScatter * d.y
            single += seen * light * (scatterR * phaseR + SIMD3(repeating: scatterM * phaseM))
            multiple += seen * light * (scatterR + SIMD3(repeating: scatterM)) * 0.0796
        }
        return (single + multiple * multi) * sunE
    }

    /// The sun's colour at the ground: white overhead, amber low down, deep orange as it sets (most of the air's
    /// reddening, as the eye's white balance follows the light).
    static func sunColour(_ s: SIMD3<Float>) -> SIMD3<Float> {
        let t = transmittance(eyeHeight, simd_normalize(SIMD3(s.x, max(s.y, 0.01), s.z)))
        let top = max(t.x, 1e-6)
        return SIMD3(1, max(pow(t.y / top, 0.8), 0.5), max(pow(t.z / top, 0.8), 0.25))
    }

    /// Godot's AgX tone mapping with its contrast lift, linear light to display (sRGB-encoded) values.
    static func display(_ linear: SIMD3<Float>) -> SIMD3<Float> {
        let inset = simd_float3x3(rows: [SIMD3(0.842479, 0.042328, 0.042376), SIMD3(0.078434, 0.878469, 0.078434),
                                         SIMD3(0.079224, 0.079166, 0.879143)])
        let outset = simd_float3x3(rows: [SIMD3(1.196879, -0.052897, -0.052972), SIMD3(-0.098021, 1.151903, -0.098043),
                                          SIMD3(-0.099030, -0.098961, 1.151074)])
        let minEV: Float = -12.47393, maxEV: Float = 4.026069
        var v = simd_max(linear, SIMD3(repeating: 1e-10)) * inset
        v = SIMD3(log2(v.x), log2(v.y), log2(v.z))
        v = simd_clamp((v - minEV) / (maxEV - minEV), SIMD3(repeating: 0), SIMD3(repeating: 1))
        let x2 = v * v, x4 = x2 * x2
        let curve = 15.5 * x4 * x2 - 40.14 * x4 * v + 31.96 * x4 - 6.868 * x2 * v + 0.4298 * x2 + 0.1191 * v - 0.00232
        let out = curve * outset
        // look.gd's adjustment_contrast.
        return simd_clamp(SIMD3(repeating: 0.5) + (out - 0.5) * 1.12, SIMD3(repeating: 0), SIMD3(repeating: 1))
    }

    private static func smoothstep(_ a: Float, _ b: Float, _ x: Float) -> Float {
        let t = max(0, min(1, (x - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }
}
