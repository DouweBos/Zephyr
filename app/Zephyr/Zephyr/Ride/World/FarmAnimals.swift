// Ride/World/FarmAnimals.swift
// Zephyr
//
// Cows, sheep and horses from Quaternius's Farm Animals pack (CC0), standing grazing and lying down, as
// world/tools/make_animals.py bakes them into Models/farm_animals.bin: triangles facing -z, each with its colour,
// smooth-shaded here as Zephyr World shades them, split only along creases sharper than `sharp`.

import Foundation
import simd

nonisolated enum FarmAnimals {
    /// Each model's triangles, by name ("cow", "cow_lying", "sheep", ...): three corners and a colour code.
    static let models: [String: [(corners: [SIMD3<Float>], code: Int)]] = {
        guard let url = Bundle.main.url(forResource: "farm_animals", withExtension: "bin"),
              let data = try? Data(contentsOf: url) else { return [:] }
        return parse(data)
    }()

    static func parse(_ data: Data) -> [String: [(corners: [SIMD3<Float>], code: Int)]] {
        var out: [String: [(corners: [SIMD3<Float>], code: Int)]] = [:]
        data.withUnsafeBytes { raw in
            var at = 0
            func u32() -> UInt32 { defer { at += 4 }; return raw.loadUnaligned(fromByteOffset: at, as: UInt32.self) }
            func f32() -> Float { defer { at += 4 }; return raw.loadUnaligned(fromByteOffset: at, as: Float.self) }
            guard raw.count >= 4 else { return }
            for _ in 0..<u32() {
                let length = Int(u32())
                let name = String(bytes: raw[at..<(at + length)], encoding: .utf8) ?? ""
                at += length
                out[name] = (0..<u32()).map { _ in
                    let corners = (0..<3).map { _ in SIMD3(f32(), f32(), f32()) }
                    return (corners, Int(u32()))
                }
            }
        }
        return out
    }

    private struct Face { var corners: [SIMD3<Float>], code: Int, normal: SIMD3<Float> }

    /// make_animals.py's SHARP: faces meeting at a steeper angle keep their own normals.
    static let sharp = Float(65 * Double.pi / 180)

    /// A model in the tile's materials, each colour code into its bucket.
    static func meshes(_ name: String, buckets: [WritableKeyPath<SceneryMeshes, WorldMesh>]) -> SceneryMeshes {
        let faces = (models[name] ?? []).compactMap { tri -> Face? in
            let normal = simd_normalize(simd_cross(tri.corners[1] - tri.corners[0], tri.corners[2] - tri.corners[0]))
            return normal.x.isFinite ? Face(corners: tri.corners, code: tri.code, normal: normal) : nil
        }
        // Faces round each corner, keyed by position (to a tenth of a millimetre) and colour, weighted by area.
        func key(_ p: SIMD3<Float>, _ code: Int) -> SIMD4<Int32> { SIMD4(SIMD3<Int32>((p * 10_000).rounded(.toNearestOrEven)), Int32(code)) }
        var around: [SIMD4<Int32>: [SIMD3<Float>]] = [:]
        for face in faces {
            let area = simd_length(simd_cross(face.corners[1] - face.corners[0], face.corners[2] - face.corners[0]))
            for p in face.corners { around[key(p, face.code), default: []].append(face.normal * area) }
        }
        let cosSharp = cos(sharp)
        var out = SceneryMeshes()
        var shared: [Int: [SIMD4<Int32>: [(normal: SIMD3<Float>, id: UInt32)]]] = [:]
        for face in faces {
            let path = buckets[min(face.code, buckets.count - 1)], bucket = min(face.code, buckets.count - 1)
            let ids = face.corners.map { p -> UInt32 in
                let k = key(p, face.code)
                let sum = (around[k] ?? []).filter { simd_dot(simd_normalize($0), face.normal) >= cosSharp }.reduce(SIMD3<Float>.zero, +)
                let normal = simd_length(sum) > 0 ? simd_normalize(sum) : face.normal
                if let hit = shared[bucket]?[k]?.first(where: { simd_dot($0.normal, normal) > 0.9999 }) { return hit.id }
                let id = out[keyPath: path].vertex(p, normal)
                shared[bucket, default: [:]][k, default: []].append((normal, id))
                return id
            }
            out[keyPath: path].triangle(ids[0], ids[1], ids[2])
        }
        return out
    }
}
