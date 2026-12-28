// Ride/World/FarmAnimals.swift
// Zephyr
//
// Cows, sheep and horses from Quaternius's Farm Animals pack (CC0), standing grazing and lying down, as
// world/tools/make_animals.py bakes them into Models/farm_animals.bin: flat triangles facing -z, each with its colour.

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

    /// A model in the tile's materials, each colour code into its bucket.
    static func meshes(_ name: String, buckets: [WritableKeyPath<SceneryMeshes, WorldMesh>]) -> SceneryMeshes {
        var out = SceneryMeshes()
        for (corners, code) in models[name] ?? [] {
            let normal = simd_normalize(simd_cross(corners[1] - corners[0], corners[2] - corners[0]))
            guard normal.x.isFinite else { continue }
            let path = buckets[min(code, buckets.count - 1)]
            let ids = corners.map { out[keyPath: path].vertex($0, normal) }
            out[keyPath: path].triangle(ids[0], ids[1], ids[2])
        }
        return out
    }
}
