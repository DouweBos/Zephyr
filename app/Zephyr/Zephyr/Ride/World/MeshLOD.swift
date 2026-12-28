// Ride/World/MeshLOD.swift
// Zephyr
//
// A lighter copy of a mesh for the distance, by vertex clustering: vertices in the same `cell` merge into their mean,
// and triangles that collapse are dropped. Crude up close, invisible a dozen metres off, and quick enough to run once.

import simd

nonisolated extension WorldMesh {
    func clustered(cell: Float) -> WorldMesh {
        guard !isEmpty else { return self }
        var clusterOf = [Int](repeating: 0, count: positions.count)
        var index: [SIMD3<Int32>: Int] = [:]
        var sums: [Cluster] = []
        for (i, p) in positions.enumerated() {
            let key = SIMD3<Int32>((p / cell).rounded(.down))
            let k = index[key] ?? {
                sums.append(Cluster())
                index[key] = sums.count - 1
                return sums.count - 1
            }()
            clusterOf[i] = k
            sums[k].position += p
            sums[k].normal += normals[i]
            sums[k].uv += uvs[i]
            sums[k].count += 1
        }
        var out = WorldMesh()
        for s in sums {
            let n = simd_length(s.normal) > 1e-6 ? simd_normalize(s.normal) : SIMD3(0, 1, 0)
            out.vertex(s.position / s.count, n, s.uv / s.count)
        }
        var seen = Set<SIMD3<UInt32>>()
        for t in stride(from: 0, to: indices.count, by: 3) {
            let a = UInt32(clusterOf[Int(indices[t])]), b = UInt32(clusterOf[Int(indices[t + 1])])
            let c = UInt32(clusterOf[Int(indices[t + 2])])
            guard a != b, b != c, a != c else { continue }
            // The same triangle from both of a thin wall's sides survives once per winding.
            let lowest = min(a, b, c)
            let key = lowest == a ? SIMD3(a, b, c) : lowest == b ? SIMD3(b, c, a) : SIMD3(c, a, b)
            guard seen.insert(key).inserted else { continue }
            out.triangle(a, b, c)
        }
        return out
    }
}

nonisolated private struct Cluster {
    var position = SIMD3<Float>.zero, normal = SIMD3<Float>.zero, uv = SIMD2<Float>.zero, count: Float = 0
}
