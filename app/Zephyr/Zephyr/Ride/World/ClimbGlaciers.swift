// Ride/World/ClimbGlaciers.swift
// Zephyr
//
// The Stelvio's snow and ice: old snow on the north slopes up high with a sharp edge against the rock, and glacier
// tongues coming down from the summits beside the pass, their ice broken into seracs, drawn out to the far tiles.

import Foundation
import simd
import ZephyrKit

nonisolated enum ClimbGlaciers {
    /// A tongue from its head down to its snout: x, y and half its width there.
    typealias Tongue = [SIMD3<Double>]

    static let tongues: [Tongue] = tongues(on: .aeolia)

    /// Up to three tongues from high points (above 2700 m) 350–2000 m off the Stelvio's upper road, 1.2 km apart,
    /// each following the fall line for up to 900 m until 2400 m or 250 m short of the road: the ones riders on the
    /// top hairpins (above 2450 m) look straight at most, over the ground, as they climb.
    static func tongues(on map: WorldMap) -> [Tongue] {
        guard let island = map.islands.first(where: { $0.id == "stelvio-prato" }),
              let road = map.roads.first(where: { $0.from == island.footJunction && $0.to == island.topJunction }) else { return [] }
        let shift = island.elevationShift, top = road.samples[road.samples.count - 1]
        let path = stride(from: road.samples.count / 2, to: road.samples.count, by: 5).map { road.samples[$0] }
        func roadDistance(_ x: Double, _ y: Double) -> Double { path.map { hypot($0.x - x, $0.y - y) }.min() ?? .infinity }
        var seeds: [SIMD3<Double>] = []  // x, y, altitude
        for x in stride(from: top.x - 5000, through: top.x + 5000, by: 200) {
            for y in stride(from: top.y - 5000, through: top.y + 5000, by: 200) where map.island(x: x, y: y)?.id == island.id {
                let alt = map.height(x: x, y: y) - shift
                guard alt > 2700, (350...2000).contains(roadDistance(x, y)) else { continue }
                seeds.append(SIMD3(x, y, alt))
            }
        }
        func walk(_ head: SIMD3<Double>) -> Tongue {
            var p = SIMD2(head.x, head.y), out: Tongue = []
            for step in 0..<45 {
                let gx = map.height(x: p.x + 15, y: p.y) - map.height(x: p.x - 15, y: p.y)
                let gy = map.height(x: p.x, y: p.y + 15) - map.height(x: p.x, y: p.y - 15)
                let fall = SIMD2(-gx, -gy) / 30
                guard simd_length(fall) > 0.03, map.height(x: p.x, y: p.y) - shift > 2400, roadDistance(p.x, p.y) > 250 else { break }
                out.append(SIMD3(p.x, p.y, 150 * (1 - Double(step) / 45 * 0.7)))
                p += simd_normalize(fall) * 20
            }
            return out
        }
        // Riders' eyes on the top hairpins, each with the way they face.
        let eyes = stride(from: road.samples.count / 2, to: road.samples.count - 2, by: 10).compactMap { i -> (RoadSample, Double)? in
            let s = road.samples[i], next = road.samples[i + 2]
            return s.elevationM - shift > 2450 ? (s, atan2(next.y - s.y, next.x - s.x)) : nil
        }
        // How often the ice ahead of a rider (within 35° of the way they face) shows over the ground.
        func inView(_ tongue: Tongue) -> Int {
            stride(from: tongue.count / 3, to: tongue.count, by: 5).map { tongue[$0] }.reduce(0) { total, p in
                let ice = map.height(x: p.x, y: p.y) + 4
                return total + eyes.filter { eye, heading in
                    let turn = remainder(atan2(p.y - eye.y, p.x - eye.x) - heading, 2 * .pi)
                    guard abs(turn) < 0.6 else { return false }
                    let from = map.height(x: eye.x, y: eye.y) + 2
                    return (1..<30).allSatisfy { k in
                        let t = Double(k) / 30
                        return map.height(x: eye.x + (p.x - eye.x) * t, y: eye.y + (p.y - eye.y) * t) < from + (ice - from) * t - 1
                    }
                }.count
            }
        }
        let candidates = seeds.map(walk).filter { tongue in
            guard tongue.count >= 10, let head = tongue.first, let snout = tongue.last else { return false }
            return roadDistance(snout.x, snout.y) < roadDistance(head.x, head.y) - 150
        }.map { (tongue: $0, view: inView($0)) }.filter { $0.view >= 4 }.sorted { $0.view > $1.view }
        var tongues: [Tongue] = []
        for candidate in candidates where tongues.count < 3 {
            guard tongues.allSatisfy({ hypot($0[0].x - candidate.tongue[0].x, $0[0].y - candidate.tongue[0].y) > 1200 }) else { continue }
            tongues.append(candidate.tongue)
        }
        return tongues
    }

    /// Whether a point lies on a tongue's ice.
    static func onIce(x: Double, y: Double) -> Bool {
        tongues.contains { tongue in
            zip(tongue, tongue.dropFirst()).contains { a, b in
                let ab = SIMD2(b.x - a.x, b.y - a.y), ap = SIMD2(x - a.x, y - a.y)
                let t = min(1, max(0, simd_dot(ap, ab) / max(simd_length_squared(ab), 1e-6)))
                return simd_length(ap - ab * t) < a.z + (b.z - a.z) * t
            }
        }
    }

    /// Old snow on the ground, 0 or 1 with a sharp edge: from about 2400 m on north-facing slopes (the ground falling
    /// toward +y) and in hollows, most of the ground above 2800 m, south faces barer, in drifts.
    static func snow(x: Double, y: Double, altitude: Double, map: WorldMap) -> Double {
        guard altitude > 2300 else { return 0 }
        let north = (map.height(x: x, y: y - 10) - map.height(x: x, y: y + 10)) / 20
        // Drifted into hollows: how far the ground lies below its surroundings 30 m off.
        let around = [(30.0, 0.0), (-30, 0), (0, 30), (0, -30)].map { map.height(x: x + $0.0, y: y + $0.1) }.reduce(0, +) / 4
        let hollow = min(max(around - map.height(x: x, y: y), -2), 4)
        let lie = 0.9 * smoothstep(2350, 2800, altitude) + 1.4 * min(max(north, 0), 0.5) - 0.3 * max(-north, 0) + 0.09 * hollow
            + 0.3 * Noise.fbm(x / 140, y / 140, octaves: 3, seed: 0x5A0) - 0.72
        return smoothstep(-0.03, 0.03, lie)
    }
}

nonisolated extension Scenery {
    /// Broken ice blocks along each tongue, bigger and closer toward the snout; the far tiles keep every other one.
    static func glaciers(_ key: TileKey, map: WorldMap, into out: inout SceneryMeshes) {
        for tongue in ClimbGlaciers.tongues {
            for (i, point) in tongue.enumerated() where key.level < 2 || i % 2 == 0 {
                let next = tongue[min(tongue.count - 1, i + 1)], prev = tongue[max(0, i - 1)]
                let heading = atan2(next.y - prev.y, next.x - prev.x), across = SIMD2(sin(heading), -cos(heading))
                let down = Double(i) / Double(tongue.count)
                for k in -5...5 {
                    let h = UInt64(bitPattern: Int64(i * 131 + k * 17 + 85 + Int(point.x)))
                    let jitter = Double((h &* 0x9E37_79B9_7F4A_7C15) >> 40 & 0xFFFF) / 65535
                    guard jitter > 0.3 - down * 0.25 else { continue }
                    let off = (Double(k) / 5.5 + (jitter - 0.5) * 0.2) * point.z
                    let x = point.x + across.x * off, y = point.y + across.y * off
                    guard x >= key.minX, x < key.minX + key.size, y >= key.minY, y < key.minY + key.size else { continue }
                    let variant = Int(jitter * 997) % seracs.count
                    let scale = Float(10 + 14 * down + jitter * 8) * (key.level < 2 ? 1 : 1.3)
                    out.place(.serac, variant: variant, seracs[variant],
                              transform: place(x, y, map.height(x: x, y: y) - Double(scale) * 0.3, turn: Float(heading + jitter * 2), scale: scale))
                }
            }
        }
    }

    /// Seracs a metre across (placed scaled up): leaning blocks of ice, broken at their tops.
    static let seracs: [SceneryMeshes] = [serac(lean: 0.15, tall: 1.4), serac(lean: -0.25, tall: 1.0), serac(lean: 0.3, tall: 0.7)]

    private static func serac(lean: Float, tall: Float) -> SceneryMeshes {
        var out = SceneryMeshes()
        out.paint.append(.loft([[0, 0, 0], [lean, tall, lean * 0.5]], radii: [[0.6, 0.45], [0.38, 0.3]], sides: 5))
        out.paint.append(.loft([[0.35, 0, 0.3], [0.35 - lean, tall * 0.6, 0.4]], radii: [[0.35, 0.3], [0.22, 0.2]], sides: 4))
        return out
    }
}
