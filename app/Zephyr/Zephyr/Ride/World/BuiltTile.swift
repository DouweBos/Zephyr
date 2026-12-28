// Ride/World/BuiltTile.swift
// Zephyr
//
// A terrain tile as GPU meshes with one part per material: near tiles split ground from shadow-casting scenery, far ones are one mesh.

import RealityKit

nonisolated enum TilePart: CaseIterable, Sendable {
    case terrain, road, water, foliage, leaves, needles, conifer, trunk, rock, wall, iron, roof, glass, paint, sprintPaint, climbPaint
    /// Lamp posts' globes, built here from their placements: pale glass by day, lit with the lamps at night.
    case lamp
    /// The night's glow round the lamps and lit windows, and the lamps' streaks on wet ground (NightGlow).
    case glow

    /// Ground and road receive shadows but don't cast them; what stands on them does, near the rider. Glow casts none.
    var isGround: Bool { self == .terrain || self == .road || self == .water || self == .glow }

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
        case .lamp: Self.globes(geometry.scenery.instances)
        case .glow: NightGlow.mesh(geometry)
        }
    }

    /// Where a lamp post's globe hangs in its own space (Scenery.lampPost), as Zephyr World lights it.
    static let lampHead = SIMD3<Float>(1.5, 4.6, 0)

    /// A glowing shell just over each lamp post's globe.
    static func globes(_ instances: [SceneryInstance]) -> WorldMesh {
        let globe = WorldMesh.ellipsoid(lampHead, radii: [0.16, 0.07, 0.16], rings: 4, segments: 8)
        var mesh = WorldMesh()
        for instance in instances where instance.kind == .lampPost {
            mesh.append(globe, transform: instance.transform)
        }
        return mesh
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
    /// Lamp globes in world space, for the lights lit nearest the camera at night.
    var lamps: [SIMD3<Float>] = []

    /// Off the main actor, while riding.
    nonisolated static func make(_ geometry: TileGeometry) async -> BuiltTile {
        let ground = Self.descriptors(geometry, ground: true)
        let scenery = Self.descriptors(geometry, ground: false)
        func resource(_ group: ([MeshDescriptor], [TilePart])) async -> TileMesh? {
            guard !group.0.isEmpty, let mesh = try? await MeshResource(from: group.0) else { return nil }
            return TileMesh(resource: mesh, parts: group.1)
        }
        var built = BuiltTile(key: geometry.key, ground: await resource(ground), scenery: await resource(scenery))
        built.lamps = Self.lamps(geometry)
        return built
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
        lamps = Self.lamps(geometry)
    }

    nonisolated static func lamps(_ geometry: TileGeometry) -> [SIMD3<Float>] {
        geometry.scenery.instances.filter { $0.kind == .lampPost }.map {
            let p = $0.transform * SIMD4(TilePart.lampHead, 1)
            return SIMD3(p.x, p.y, p.z)
        }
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
