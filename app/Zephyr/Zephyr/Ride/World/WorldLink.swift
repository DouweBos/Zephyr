// Ride/World/WorldLink.swift
// Zephyr
//
// The messages Zephyr sends the ride engine: each frame's camera and riders, their looks and names, the atmosphere
// and an event's course. Binary and little-endian; each message is a type byte and a payload length, so a reader can
// skip what it doesn't know. The engine's zwl crate reads them; the world's own messages (hello, models, tiles, land
// cover) its world builder writes itself.

import Foundation
import simd
import SwiftUI
import ZephyrKit

nonisolated enum WorldLink {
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
        mutating func u32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }
        mutating func f32(_ v: Float) { u32(v.bitPattern) }
        /// Bulk arrays go in as they lie in memory: every Apple platform is little-endian.
        mutating func floats(_ v: [Float]) { v.withUnsafeBytes { data.append(contentsOf: $0) } }

        mutating func string(_ s: String) {
            let bytes = Array(s.utf8)
            u8(UInt8(bytes.count))
            data.append(contentsOf: bytes)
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
