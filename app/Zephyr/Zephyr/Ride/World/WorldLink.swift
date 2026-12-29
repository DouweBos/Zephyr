// Ride/World/WorldLink.swift
// Zephyr
//
// The messages Zephyr sends Zephyr World, the Mac's Godot renderer: the scenery's models once, the island's tiles as
// they stream in and out, and each frame's camera and riders. Binary and little-endian; each message is a type byte
// and a payload length, so a reader can skip what it doesn't know. world/scripts/link_reader.gd reads them.

import Foundation
import simd
import SwiftUI
import ZephyrKit

nonisolated enum WorldLink {
    static let version: UInt32 = 9

    enum Message: UInt8 {
        case hello = 1, model, tile, tileRemove, frame, rider, view
        /// A rider's Garage look, before their `rider`: what Zephyr World prints and paints that the parts' colours don't say.
        case look
        /// The names over the riders, about once a second: whether they show, then each rider's name and w/kg.
        case tags
        /// The hour and the weather, when they change.
        case atmosphere
        /// Aeolia's regions as an RGBA picture, once after the models: the terrain shader paints its ground from it.
        case landCover
        /// An event's start and finish arches, painted lines and pen barriers, once the ride is an event (EventCourse).
        case course
        /// A still for the ride's gallery: drawn once offscreen from its own camera and written as a JPEG where it says.
        case snap
    }

    /// What the renderer sends back, framed the same way.
    enum Reply: UInt8 {
        /// The id of the layer it draws into, for a `CALayerHost`; 0 when it draws in a window of its own.
        case surface = 1
        /// Straight after connecting: 1 when it dresses the riders with its own bodies and bikes, so their parts' meshes
        /// needn't be sent, only how each is painted.
        case dressing
        /// How many tiles it has built since the ride began (u32), as they change.
        case progress
        /// The tiles round the rider are in and its cover is lifting: the ride can begin.
        case ready
        /// A still asked for by `snap` (u32 id) is written (u8 1) or couldn't be (0).
        case snapped
    }

    /// What a frame shows: the camera, and each rider's pieces (as `rider` sent them) in world space, with how far
    /// out of the saddle they are (0 seated, 1 standing) and how much of that is a sprint (0 climbing, 1 sprinting);
    /// then which camera it is, so the rider's eye can hide your own head.
    struct Frame: Sendable {
        var camera: simd_float4x4
        var fieldOfView: Float
        var riders: [[simd_float4x4]]
        var standing: [Float]
        var sprint: [Float] = []
        var view = RideCamera.chase
    }

    static func hello() -> Data {
        var out = Writer()
        out.u32(version)
        out.f32(Float(IslandTerrain.seaLevel))
        let sun = WorldLight.sunDirection
        out.floats([sun.x, sun.y, sun.z])
        return out.message(.hello)
    }

    /// One scenery model, part by part, for kinds the renderer has no model of its own for.
    static func model(_ kind: SceneryKind, variant: Int, _ model: SceneryMeshes) -> Data {
        var out = Writer()
        out.u8(kind.rawValue)
        out.u8(UInt8(variant))
        let parts = model.parts.filter { !$0.mesh.isEmpty }
        out.u8(UInt8(parts.count))
        for part in parts {
            out.string(part.name)
            out.mesh(part.mesh)
        }
        return out.message(.model)
    }

    /// Every near model, by kind and variant.
    static var models: [Data] {
        modelSets.flatMap { kind, variants in variants.enumerated().map { model(kind, variant: $0, $1) } }
    }

    /// The models `models` sends, by kind, each kind's variants in order.
    static var modelSets: [(SceneryKind, [SceneryMeshes])] {
        let sets: [(SceneryKind, [SceneryMeshes])] = [
            (.broadleaf, Scenery.broadleaf), (.shrub, Scenery.shrubs), (.conifer, Scenery.conifers), (.poplar, [Scenery.poplar]),
            (.rock, Scenery.rocks), (.house, Scenery.houses), (.windmill, [Scenery.windmill]), (.lighthouse, [Scenery.lighthouse]),
            (.lampPost, [Scenery.lampPost]), (.stoneWall, [Scenery.stoneWall]),
            (.railing, [Scenery.railing]),
            (.kmMarker, [Scenery.kilometreStone]), (.hairpinSign, [Scenery.hairpinPlate]), (.summitTower, [Scenery.summitTower]),
            (.pier, [Scenery.concreteBlock, Scenery.stoneBlock]), (.deck, [Scenery.concreteBlock, Scenery.stoneBlock]),
            (.pylon, [Scenery.concreteBlock]), (.cable, [Scenery.cableBlock]),
            (.belfry, [Scenery.belfry]), (.chapel, [Scenery.chapel]), (.beacon, [Scenery.beacon]),
            (.fort, [Scenery.fort]), (.refuge, [Scenery.refuge]), (.marketHall, [Scenery.marketHall]),
            (.sprintBanner, Scenery.sprintBanners), (.climbBanner, Scenery.climbBanners), (.boat, [Scenery.boat]),
            (.farHouse, Scenery.farHouses),
            (.segmentBoard, Scenery.segmentBoards), (.startLine, Scenery.startLines), (.finishLine, Scenery.finishLines),
            (.quay, Scenery.quays), (.parapet, Scenery.parapets), (.snowPole, [Scenery.snowPole]),
            (.vineBlock, [Scenery.vineBlock]), (.tussock, Scenery.tussocks), (.pool, Scenery.pools), (.digit, Scenery.digits),
            (.climbHouse, Scenery.climbHouses), (.farClimbHouse, Scenery.farClimbHouses), (.climbFeature, Scenery.climbFeatures),
            (.snowBank, Scenery.snowBanks), (.serac, Scenery.seracs)
        ]
        return sets + Scenery.lifeModels
    }

    static func tile(_ tile: TileGeometry) -> Data {
        var out = Writer()
        out.key(tile.key)
        out.mesh(tile.terrain)
        out.mesh(tile.road)
        out.mesh(tile.water)
        out.u32(UInt32(tile.scenery.instances.count))
        for instance in tile.scenery.instances {
            out.u8(instance.kind.rawValue)
            out.u8(instance.variant)
            out.transform(instance.transform)
        }
        return out.message(.tile)
    }

    static func tileRemove(_ key: TileKey) -> Data {
        var out = Writer()
        out.key(key)
        return out.message(.tileRemove)
    }

    /// A rider and their bike, piece by piece, each with its painted parts, after their build and frame size (its pieces'
    /// transforms already carry that scale); sent once per rider. Without `meshes`, for a renderer that dresses the
    /// riders itself, the parts go empty: the meshes are most of a ride's stream.
    @MainActor
    static func rider(_ index: Int, _ avatar: RiderAvatar, meshes: Bool = true) -> Data {
        var out = Writer()
        out.u8(UInt8(index))
        out.u8(UInt8(avatar.build.rawValue))
        out.f32(avatar.frameScale)
        out.u8(UInt8(avatar.pieces.count))
        for piece in avatar.pieces {
            let parts = piece.parts.filter { !$0.0.isEmpty }
            out.u8(UInt8(parts.count))
            for (mesh, surface) in parts {
                let color = surface.color.resolve(in: EnvironmentValues())
                out.floats([color.red, color.green, color.blue, surface.roughness, surface.metallic, surface.clearcoat])
                out.u8(surface.sheen ? 1 : 0)
                out.u8(surface.finish.rawValue)
                out.u8(UInt8(surface.cover?.rawValue ?? 255))
                out.mesh(meshes ? mesh : WorldMesh())
            }
        }
        return out.message(.rider)
    }

    /// The Garage's choices beyond the parts' paint: the kit's design and sponsor, helmet, lens, hair and the frame's fade
    /// colours, rim depth (mm), tan walls and hair style. Bots send none and keep the renderer's own variety.
    static func look(_ index: Int, _ look: RiderLook) -> Data {
        var out = Writer()
        out.u8(UInt8(index))
        out.u8(UInt8(look.design.rawValue))
        out.u8(UInt8(look.sponsor.rawValue))
        for color in [Theme.World.kit(look.helmet), Theme.World.lens(look.lens), Theme.World.hair(look.hair), Theme.World.kit(look.fade)] {
            let c = color.resolve(in: EnvironmentValues())
            out.floats([c.red, c.green, c.blue])
        }
        out.u8(UInt8(look.rims.millimetres))
        out.u8(look.tanWalls ? 1 : 0)
        out.u8(UInt8(look.wornHairStyle.rawValue))
        return out.message(.look)
    }

    struct Tag: Equatable, Sendable {
        var index: Int
        var name: String
        var wattsPerKg: Double
    }

    static func tags(_ tags: [Tag], shown: Bool) -> Data {
        var out = Writer()
        out.u8(shown ? 1 : 0)
        out.u8(UInt8(tags.count))
        for tag in tags {
            out.u8(UInt8(tag.index))
            out.string(String(tag.name.prefix(40)))
            out.f32(Float(tag.wattsPerKg))
        }
        return out.message(.tags)
    }

    /// The hour and the weather: the solar hour, the sun's and moon's directions, the light that casts the shadows (its
    /// strength and whether it's the moon), daylight, the lamps, clouds, fog, rain, wet roads and the wind (m/s, from).
    static func atmosphere(_ a: Atmosphere) -> Data {
        var out = Writer()
        let sun = a.sun.direction, moon = a.moon.direction, key = a.keyLight
        out.floats([Float(a.hour), Float(sun.x), Float(sun.y), Float(sun.z), Float(moon.x), Float(moon.y), Float(moon.z),
                    Float(key.strength)])
        out.u8(key.isMoon ? 1 : 0)
        out.floats([a.daylight, a.lights, a.weather.clouds, a.weather.fog, a.weather.rain, a.wetness, a.weather.windSpeed,
                    a.weather.windFrom].map(Float.init))
        return out.message(.atmosphere)
    }

    /// The event's name for its banners, then each piece: what it is, the road's half-width there and where it stands.
    static func course(_ course: EventCourse) -> Data {
        var out = Writer()
        out.string(String(course.name.prefix(60)))
        out.u32(UInt32(course.placed.count))
        for placed in course.placed {
            out.u8(placed.piece.rawValue)
            out.f32(placed.halfWidth)
            out.transform(placed.transform)
        }
        return out.message(.course)
    }

    /// Where a gallery still is taken from, and whether it's through the rider's eye (drawn without their head).
    struct StillCamera {
        var transform: simd_float4x4
        var fieldOfView: Float
        var throughEye = false
    }

    /// A gallery still: its id, the camera's transform and field of view, the picture's size in pixels, the JPEG's
    /// quality (0–100), through the rider's eye (u8), then the file to write, its path's length in two bytes.
    static func snap(id: UInt32, camera: StillCamera, size: (width: Int, height: Int), quality: Int, path: String) -> Data {
        var out = Writer()
        out.u32(id)
        out.transform(camera.transform)
        out.f32(camera.fieldOfView)
        out.u16(UInt16(size.width))
        out.u16(UInt16(size.height))
        out.u8(UInt8(quality))
        out.u8(camera.throughEye ? 1 : 0)
        let bytes = Array(path.utf8)
        out.u16(UInt16(bytes.count))
        out.data.append(contentsOf: bytes)
        return out.message(.snap)
    }

    /// The size, in points, of the view the world fills, and its scale.
    static func view(width: Double, height: Double, scale: Double) -> Data {
        var out = Writer()
        out.floats([Float(width), Float(height), Float(scale)])
        return out.message(.view)
    }

    /// Takes the whole replies off the front of `buffer`, leaving any partial one for the next read.
    static func replies(_ buffer: inout Data) -> [(Reply, Data)] {
        var out: [(Reply, Data)] = []
        while buffer.count >= 5 {
            let start = buffer.startIndex
            let length = Int(buffer.subdata(in: (start + 1)..<(start + 5)).withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) }.littleEndian)
            guard buffer.count >= 5 + length else { break }
            if let type = Reply(rawValue: buffer[start]) { out.append((type, buffer.subdata(in: (start + 5)..<(start + 5 + length)))) }
            buffer = buffer.subdata(in: (start + 5 + length)..<buffer.endIndex)
        }
        return out
    }

    static func frame(_ frame: Frame) -> Data {
        var out = Writer()
        out.transform(frame.camera)
        out.f32(frame.fieldOfView)
        out.u8(UInt8(frame.riders.count))
        for (k, pieces) in frame.riders.enumerated() {
            out.u8(UInt8(pieces.count))
            pieces.forEach { out.transform($0) }
            out.f32(k < frame.standing.count ? frame.standing[k] : 0)
            out.f32(k < frame.sprint.count ? frame.sprint[k] : 0)
        }
        out.u8(UInt8(RideCamera.allCases.firstIndex(of: frame.view) ?? 0))
        return out.message(.frame)
    }

    struct Writer {
        var data = Data()

        mutating func u8(_ v: UInt8) { data.append(v) }
        mutating func u16(_ v: UInt16) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        mutating func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        mutating func i32(_ v: Int32) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        mutating func f32(_ v: Float) { u32(v.bitPattern) }
        /// Bulk arrays go in as they lie in memory: every Apple platform is little-endian.
        mutating func floats(_ v: [Float]) { v.withUnsafeBytes { data.append(contentsOf: $0) } }

        mutating func string(_ s: String) {
            let bytes = Array(s.utf8)
            u8(UInt8(bytes.count))
            data.append(contentsOf: bytes)
        }

        mutating func key(_ key: TileKey) {
            u8(UInt8(key.level))
            i32(Int32(key.x))
            i32(Int32(key.y))
        }

        /// Positions, normals and uvs packed tight (SIMD3 pads to 16 bytes in memory), then the indices.
        mutating func mesh(_ mesh: WorldMesh) {
            u32(UInt32(mesh.positions.count))
            floats(mesh.positions.flatMap { [$0.x, $0.y, $0.z] })
            floats(mesh.normals.flatMap { [$0.x, $0.y, $0.z] })
            floats(mesh.uvs.flatMap { [$0.x, $0.y] })
            u32(UInt32(mesh.indices.count))
            mesh.indices.withUnsafeBytes { data.append(contentsOf: $0) }
        }

        /// The basis columns and the origin: a Godot Transform3D's layout.
        mutating func transform(_ m: simd_float4x4) {
            for column in [m.columns.0, m.columns.1, m.columns.2, m.columns.3] { floats([column.x, column.y, column.z]) }
        }

        func message(_ type: Message) -> Data {
            var out = Data([type.rawValue])
            withUnsafeBytes(of: UInt32(data.count).littleEndian) { out.append(contentsOf: $0) }
            return out + data
        }
    }
}
