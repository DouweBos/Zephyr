// Ride/World/SkyPainter.swift
// Zephyr
//
// The Garage's sky light as an equirectangular image, painted as Zephyr World's sky.gdshader draws it: the air's
// light (SkyAir) along each view, and cumulus marched through as a lit layer from 1200 to 3200 m, their bases shaded
// and their tops bright toward the sun, more and taller with the clouds, closing to a grey deck when overcast. Rows run
// from straight up (top) to straight down (bottom); columns go round from +x.

import CoreGraphics
import Foundation
import simd

nonisolated enum SkyPainter {
    static let cloudBase: Float = 1200
    static let cloudTop: Float = 3200
    /// The display exposure the sky is tone mapped at, Zephyr World's daytime one.
    static let exposure: Float = 1

    /// `sun` towards the sun (painted no lower than 2° up: night tints the day's sky), `clouds` and `fog` as
    /// WeatherConditions'.
    static func image(width: Int, height: Int, sun: SIMD3<Float>, clouds: Float = 0.12, fog: Float = 0) -> CGImage? {
        let s = lifted(sun)
        let air = Air(sun: s, clouds: clouds, fog: fog)
        var bytes = [UInt8](repeating: 255, count: width * height * 4)
        bytes.withUnsafeMutableBufferPointer { out in
            let base = out.baseAddress!
            DispatchQueue.concurrentPerform(iterations: height) { row in
                let lat = (0.5 - (Float(row) + 0.5) / Float(height)) * .pi
                for column in 0..<width {
                    let lon = (Float(column) + 0.5) / Float(width) * 2 * .pi
                    let dir = SIMD3(cos(lon) * cos(lat), sin(lat), sin(lon) * cos(lat))
                    let c = SkyAir.display(air.color(dir) * exposure)
                    let k = (row * width + column) * 4
                    base[k] = UInt8(c.x * 255)
                    base[k + 1] = UInt8(c.y * 255)
                    base[k + 2] = UInt8(c.z * 255)
                }
            }
        }
        return rgbaImage(bytes, width: width, height: height)
    }

    /// What the clouds along `dir` send toward the eye (xyz, linear) and how much sky shows through them (w).
    static func cloud(_ dir: SIMD3<Float>, sun: SIMD3<Float>, clouds: Float) -> SIMD4<Float> {
        Air(sun: lifted(sun), clouds: clouds, fog: 0).march(simd_normalize(dir))
    }

    /// The sky's linear light along `dir`, for tests and probes.
    static func light(_ dir: SIMD3<Float>, sun: SIMD3<Float>, clouds: Float = 0.12, fog: Float = 0) -> SIMD3<Float> {
        Air(sun: lifted(sun), clouds: clouds, fog: fog).color(simd_normalize(dir))
    }

    private static func lifted(_ sun: SIMD3<Float>) -> SIMD3<Float> {
        let flat = simd_length(SIMD2(sun.x, sun.z)) > 1e-4 ? simd_normalize(SIMD2(sun.x, sun.z)) : SIMD2(1, 0)
        let e = max(asin(max(-1, min(1, simd_normalize(sun).y))), 2 * .pi / 180)
        return SIMD3(flat.x * cos(e), sin(e), flat.y * cos(e))
    }

    /// One painting's light: the air's radiance tabulated by height and angle round from the sun, and the clouds'.
    private struct Air {
        let sun: SIMD3<Float>, clouds: Float, fog: Float
        let zenith: SIMD3<Float>, sunLight: SIMD3<Float>, keyLight: SIMD3<Float>, ambient: SIMD3<Float>
        let table: [SIMD3<Float>]
        let map: CloudMap?
        static let rows = 48, columns = 37

        init(sun: SIMD3<Float>, clouds: Float, fog: Float, tabulated: Bool = true) {
            self.sun = sun
            self.clouds = max(0, min(1, clouds))
            self.fog = fog
            let flat = simd_normalize(SIMD2(sun.x, sun.z))
            var table: [SIMD3<Float>] = []
            for r in 0..<(tabulated ? Self.rows : 0) {
                // Rows packed toward the horizon, where the sky changes fastest.
                let t = Float(r) / Float(Self.rows - 1), e = t * t * .pi / 2
                for c in 0..<Self.columns {
                    let a = Float(c) / Float(Self.columns - 1) * .pi
                    let around = SIMD2(flat.x * cos(a) - flat.y * sin(a), flat.x * sin(a) + flat.y * cos(a))
                    table.append(SkyAir.radiance(SIMD3(around.x * cos(e), max(sin(e), 0.001), around.y * cos(e)), sun))
                }
            }
            self.table = table
            map = self.clouds > 0.01 ? CloudMap(sun: sun, clouds: self.clouds, size: tabulated ? 320 : 96) : nil
            zenith = SkyAir.radiance(SIMD3(0, 1, 0), sun)
            sunLight = SkyAir.transmittance(2600, sun) * SkyAir.sunE
            // Sunlight reaches a cloud's lit side through more air than the straight path, so late-day tops go peach.
            let key = sunLight * 0.22
            keyLight = key * SIMD3(pow(key.x / max(key.x, 1e-6), 0.6), pow(key.y / max(key.x, 1e-6), 0.6), pow(key.z / max(key.x, 1e-6), 0.6))
            // Lit from above by the sky and from below by the sunlit land.
            ambient = zenith * 0.85 + sunLight * (max(sun.y, 0) * 0.012 + 0.006 * min(1, max(0, sun.y / 0.05)))
        }

        func air(_ v: SIMD3<Float>) -> SIMD3<Float> {
            guard !table.isEmpty else { return SkyAir.radiance(simd_normalize(SIMD3(v.x, max(v.y, 0.001), v.z)), sun) }
            let e = asin(max(0.001, min(1, v.y)))
            let flat = simd_normalize(SIMD2(sun.x, sun.z))
            let dir = SIMD2(v.x, v.z)
            let a = simd_length(dir) > 1e-5 ? acos(max(-1, min(1, simd_dot(simd_normalize(dir), flat)))) : 0
            let fr = sqrt(e / (.pi / 2)) * Float(Self.rows - 1), fc = a / .pi * Float(Self.columns - 1)
            let r0 = min(Int(fr), Self.rows - 2), c0 = min(Int(fc), Self.columns - 2)
            let tr = fr - Float(r0), tc = fc - Float(c0)
            func at(_ r: Int, _ c: Int) -> SIMD3<Float> { table[r * Self.columns + c] }
            return simd_mix(simd_mix(at(r0, c0), at(r0, c0 + 1), SIMD3(repeating: tc)),
                            simd_mix(at(r0 + 1, c0), at(r0 + 1, c0 + 1), SIMD3(repeating: tc)), SIMD3(repeating: tr))
        }

        func color(_ dir: SIMD3<Float>) -> SIMD3<Float> {
            // Below the horizon the sky is seen mirrored, darkening downward.
            let v = SIMD3(dir.x, abs(dir.y), dir.z)
            var sky = air(v)
            let cloud = march(v)
            sky = sky * cloud.w + SIMD3(cloud.x, cloud.y, cloud.z)
            // Overcast closes the gaps into one grey deck, lit from above.
            let deck = smooth(0.8, 1.0, clouds)
            let lum = simd_dot(sunLight, SIMD3(0.3, 0.5, 0.2)) * max(sun.y, 0) * 0.05 + simd_dot(zenith, SIMD3(0.3, 0.5, 0.2)) * 0.9
            let rough = 0.85 + 0.3 * SkyNoise.value(v.x / (v.y + 0.08) * 3, v.z / (v.y + 0.08) * 3)
            sky = simd_mix(sky, simd_mix(SIMD3(0.92, 0.95, 1.0), SIMD3(0.85, 0.87, 0.9), SIMD3(repeating: fog)) * lum * rough,
                           SIMD3(repeating: deck))
            // Fog hides the sky toward the horizon in its own grey.
            let fogColor = simd_mix(SIMD3(0.55, 0.58, 0.62) * (zenith.z * 2.5 + 0.004), sky, SIMD3(repeating: 0.25))
            sky = simd_mix(sky, fogColor, SIMD3(repeating: fog * (1 - smooth(0, 0.6, v.y) * 0.6)))
            // The sun's disc, hidden by cloud.
            let toSun = simd_dot(dir, sun)
            if dir.y > 0, toSun > 0.9995 {
                sky += sunLight * 4 * smooth(0.99955, 0.9998, toSun) * pow(cloud.w, 3) * (1 - deck)
            }
            if dir.y < 0 { sky *= 0.6 + (0.25 - 0.6) * smooth(0, 0.4, -dir.y) }
            return sky
        }

        /// The light the clouds send toward the eye along `v` (xyz) and how much sky shows through them (w): the ray
        /// stepped up through the layer, each step reading the cloud map's towers and their sunlight.
        func march(_ v: SIMD3<Float>) -> SIMD4<Float> {
            guard v.y > 0.004, let map else { return SIMD4(0, 0, 0, 1) }
            let c = simd_dot(v, sun)
            let phase = (hg(c, -0.2) + hg(c, 0.8)) * 0.5 * 4 + 0.3
            let range = SkyPainter.cloudTop - SkyPainter.cloudBase
            var trans: Float = 1, light = SIMD3<Float>.zero
            let t0 = (SkyPainter.cloudBase - SkyAir.eyeHeight) / v.y
            let t1 = min((SkyPainter.cloudTop - SkyAir.eyeHeight) / v.y, t0 + 6000)
            let steps = 20, dt = (t1 - t0) / Float(steps)
            // A different start along each ray trades the steps' bands for a fine grain.
            let jitter = fract(sin(simd_dot(v, SIMD3(12.9898, 78.233, 37.719))) * 43758.547)
            for k in 0..<steps {
                let t = t0 + dt * (Float(k) + jitter)
                let frac = (SkyAir.eyeHeight + v.y * t - SkyPainter.cloudBase) / range
                guard let cell = map.sample(v.x * t, v.z * t) else { break }
                // Inside a tower below its rounded top: denser toward its core.
                let d = smooth(frac - 0.02, frac + 0.18, cell.height)
                guard d > 0.003 else { continue }
                let powder = 1 - exp(-d * 2)
                let lum = keyLight * cell.light * phase * (0.7 + 0.7 * powder) + ambient * (0.4 + 0.8 * frac)
                let a = 1 - exp(-d * 0.0035 * dt)
                light += trans * lum * a
                trans *= 1 - a
                if trans < 0.04 { break }
            }
            // Far clouds sink into the air in front of them, and fade before the map's edge.
            let haze = exp(-t0 / 70_000) * (1 - smooth(0.7, 1, t0 / map.reach))
            return SIMD4(light * haze, 1 + (trans - 1) * haze)
        }

        private func hg(_ c: Float, _ g: Float) -> Float { 0.0795775 * (1 - g * g) / pow(1 + g * g - 2 * g * c, 1.5) }
    }

    /// The cloud layer from above, round the camera: each cell's tower height (a share of the layer) and the sunlight
    /// reaching its top past the towers between it and the sun.
    fileprivate struct CloudMap {
        let size: Int
        /// Metres from the camera to the map's edge.
        let reach: Float = 30_000
        private var height: [Float], sunlight: [Float] = []

        struct Cell { var height: Float, light: Float }

        init(sun: SIMD3<Float>, clouds: Float, size n: Int) {
            size = n
            let reach = reach, edge = 0.62 - clouds * 0.45
            var height = [Float](repeating: 0, count: n * n)
            height.withUnsafeMutableBufferPointer { out in
                let base = out.baseAddress!
                DispatchQueue.concurrentPerform(iterations: n) { j in
                    for i in 0..<n {
                        let x = (Float(i) / Float(n - 1) * 2 - 1) * reach, z = (Float(j) / Float(n - 1) * 2 - 1) * reach
                        let u = x / 16_000, w = z / 16_000
                        let weather = SkyNoise.value(u * 13, w * 13) * 0.7 + SkyNoise.value(u * 41 + 0.37, w * 41 + 0.37) * 0.3
                        let cover = smooth(edge, edge + 0.25, weather)
                        guard cover > 0 else { continue }
                        let shape = SkyNoise.value(x / 1300, z / 1300) * 0.65 + SkyNoise.value(x / 620 + 3.1, z / 620 + 1.7) * 0.35
                        var h = max(0, min(1, (shape * (0.25 + 0.75 * cover) - (1 - cover)) / max(cover, 0.05)))
                        // Billows erode the edges into cauliflower.
                        let billow = SkyNoise.value(x / 330 + 0.5, z / 330 + 0.5)
                        h = max(0, min(1, (h - (1 - billow) * 0.3) / 0.7))
                        base[j * n + i] = h * (0.25 + 0.75 * cover)
                    }
                }
            }
            self.height = height
            let heights = height
            // Light toward the sun: rising with it, through the towers in its way.
            let flat = simd_length(SIMD2(sun.x, sun.z)) > 1e-4 ? simd_normalize(SIMD2(sun.x, sun.z)) : SIMD2(1, 0)
            let rise = sun.y / max(simd_length(SIMD2(sun.x, sun.z)), 0.05)
            let range = SkyPainter.cloudTop - SkyPainter.cloudBase
            let map = self
            var sunlight = [Float](repeating: 1, count: n * n)
            sunlight.withUnsafeMutableBufferPointer { out in
                let base = out.baseAddress!
                DispatchQueue.concurrentPerform(iterations: n) { j in
                    for i in 0..<n where heights[j * n + i] > 0 {
                        let x = (Float(i) / Float(n - 1) * 2 - 1) * reach, z = (Float(j) / Float(n - 1) * 2 - 1) * reach
                        let top = heights[j * n + i] * range
                        var od: Float = 0, step: Float = 70, along: Float = 0
                        for _ in 0..<5 {
                            along += step
                            let q = map.sample(x + flat.x * along, z + flat.y * along)?.height ?? 0
                            od += max(0, q * range - (top * 0.6 + along * rise)) * step * 0.01
                            step *= 2
                        }
                        base[j * n + i] = max(exp(-od * 0.05), 0.25 * exp(-od * 0.0125))
                    }
                }
            }
            self.sunlight = sunlight
        }

        func sample(_ x: Float, _ z: Float) -> Cell? {
            let n = size
            let fx = (x / reach + 1) / 2 * Float(n - 1), fz = (z / reach + 1) / 2 * Float(n - 1)
            guard fx >= 0, fz >= 0, fx < Float(n - 1), fz < Float(n - 1) else { return nil }
            let i = Int(fx), j = Int(fz), tx = fx - Float(i), tz = fz - Float(j)
            func mix(_ a: [Float]) -> Float {
                let k = j * n + i
                let top = a[k] + (a[k + 1] - a[k]) * tx, bottom = a[k + n] + (a[k + n + 1] - a[k + n]) * tx
                return top + (bottom - top) * tz
            }
            return Cell(height: mix(height), light: sunlight.isEmpty ? 1 : mix(sunlight))
        }
    }

    fileprivate static func fract(_ x: Float) -> Float { x - floor(x) }

    fileprivate static func smooth(_ a: Float, _ b: Float, _ x: Float) -> Float {
        let t = max(0, min(1, (x - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }
}

/// Value noise for the clouds, smooth and repeating every 256 cells.
nonisolated enum SkyNoise {
    private static let lattice: [Float] = {
        var state: UInt64 = 0x9E37_79B9_7F4A_7C15
        return (0..<(256 * 256 * 4)).map { _ in
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Float(state >> 40) / Float(1 << 24)
        }
    }()

    private static func at(_ x: Int, _ y: Int, _ z: Int = 0) -> Float { lattice[((z & 3) * 256 + (y & 255)) * 256 + (x & 255)] }

    static func value(_ x: Float, _ y: Float) -> Float {
        let fx = floor(x), fy = floor(y), ix = Int(fx), iy = Int(fy)
        let tx = x - fx, ty = y - fy
        let ux = tx * tx * (3 - 2 * tx), uy = ty * ty * (3 - 2 * ty)
        let a = at(ix, iy), b = at(ix + 1, iy), c = at(ix, iy + 1), d = at(ix + 1, iy + 1)
        return a + (b - a) * ux + (c - a) * uy + (a - b - c + d) * ux * uy
    }
}

extension SkyPainter {
    static func rgbaImage(_ bytes: [UInt8], width: Int, height: Int) -> CGImage? {
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: width * 4,
                       space: space, bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}
