// Ride/World/BuiltTile.swift
// Zephyr
//
// A terrain tile as GPU meshes with one part per material: near tiles split ground from shadow-casting scenery, far ones are one mesh.

import RealityKit

nonisolated enum TilePart: CaseIterable, Sendable {
    case terrain, road, water, foliage, leaves, needles, conifer, trunk, rock, wall, iron, roof, glass, paint, sprintPaint, climbPaint

    /// Ground and road receive shadows but don't cast them; what stands on them does, near the rider.
    var isGround: Bool { self == .terrain || self == .road || self == .water }

    // swiftlint:disable:next cyclomatic_complexity
    func mesh(in geometry: TileGeometry) -> WorldMesh {
        switch self {
        case .terrain: geometry.terrain
        case .road: geometry.road
        case .water: geometry.water
        case .foliage: geometry.scenery.foliage
        case .leaves: geometry.scenery.leaves
        case .needles: geometry.scenery.needles
        case .conifer: geometry.scenery.conifer
        case .trunk: geometry.scenery.trunk
        case .rock: geometry.scenery.rock
        case .wall: geometry.scenery.wall
        case .iron: geometry.scenery.iron
        case .roof: geometry.scenery.roof
        case .glass: geometry.scenery.glass
        case .paint: geometry.scenery.paint
        case .sprintPaint: geometry.scenery.sprintPaint
        case .climbPaint: geometry.scenery.climbPaint
        }
    }
}

/// One mesh and the parts its material indices point at. RealityKit's per-frame cost grows with entities, not triangles.
struct TileMesh: @unchecked Sendable {
    let resource: MeshResource
    let parts: [TilePart]
}

struct BuiltTile: @unchecked Sendable {
    let key: TileKey
    let ground: TileMesh?
    let scenery: TileMesh?

    /// Off the main actor, while riding.
    nonisolated static func make(_ geometry: TileGeometry) async -> BuiltTile {
        let ground = Self.descriptors(geometry, ground: true)
        let scenery = Self.descriptors(geometry, ground: false)
        func resource(_ group: ([MeshDescriptor], [TilePart])) async -> TileMesh? {
            guard !group.0.isEmpty, let mesh = try? await MeshResource(from: group.0) else { return nil }
            return TileMesh(resource: mesh, parts: group.1)
        }
        return BuiltTile(key: geometry.key, ground: await resource(ground), scenery: await resource(scenery))
    }

    /// At once, for previews and snapshots.
    init(_ geometry: TileGeometry) {
        func resource(_ group: ([MeshDescriptor], [TilePart])) -> TileMesh? {
            guard !group.0.isEmpty, let mesh = try? MeshResource.generate(from: group.0) else { return nil }
            return TileMesh(resource: mesh, parts: group.1)
        }
        key = geometry.key
        ground = resource(Self.descriptors(geometry, ground: true))
        scenery = resource(Self.descriptors(geometry, ground: false))
    }

    nonisolated init(key: TileKey, ground: TileMesh?, scenery: TileMesh?) {
        self.key = key
        self.ground = ground
        self.scenery = scenery
    }

    nonisolated private static func descriptors(_ geometry: TileGeometry, ground: Bool) -> ([MeshDescriptor], [TilePart]) {
        var descriptors: [MeshDescriptor] = []
        var parts: [TilePart] = []
        for part in TilePart.allCases where (part.isGround || geometry.key.level > 0) == ground {
            let mesh = part.mesh(in: geometry)
            guard !mesh.isEmpty else { continue }
            descriptors.append(mesh.descriptor(named: "\(part)", material: UInt32(parts.count)))
            parts.append(part)
        }
        return (descriptors, parts)
    }
}
