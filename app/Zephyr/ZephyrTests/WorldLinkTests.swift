import Foundation
import RealityKit
import simd
import Testing
import ZephyrKit
@testable import Zephyr

/// The messages the app still sends the ride engine: its riders, their looks and names, each frame and the atmosphere.
@MainActor
struct WorldLinkTests {
    @Test func aRendererThatDressesItsRidersGetsThemLean() {
        let avatar = RiderAvatar(kit: RiderAvatar.Kit(build: .rouleur))
        let full = WorldLink.rider(0, avatar), lean = WorldLink.rider(0, avatar, meshes: false)
        // Same header and parts, no geometry: the paint still goes so the kit is right.
        #expect(lean[5] == 0 && lean[6] == full[6])
        #expect(lean.count * 20 < full.count)
    }

    @Test func framesCarryEachRidersStanding() {
        let frame = WorldLink.Frame(camera: matrix_identity_float4x4, fieldOfView: 50,
                                    riders: [[matrix_identity_float4x4], []], standing: [0.75, 0], sprint: [0.5, 0])
        let data = WorldLink.frame(frame)
        // Type, length, camera, field of view, rider count; then pieces, transforms, standing and sprint per rider.
        let first = 1 + 4 + 48 + 4 + 1
        #expect(data.count == first + (1 + 48 + 8) + (1 + 8) + 1)
        let float = { (at: Int) in data.subdata(in: at..<(at + 4)).withUnsafeBytes { $0.loadUnaligned(as: Float.self) } }
        #expect(float(first + 49) == 0.75)
        #expect(float(first + 53) == 0.5)
    }

    @Test func ridersCarryTheirBuildAndFrameSize() {
        let avatar = RiderAvatar(kit: RiderAvatar.Kit(build: .rouleur))
        let data = WorldLink.rider(3, avatar)
        // Type, length, then index, build and frame scale.
        #expect(data[5] == 3)
        #expect(data[6] == UInt8(RiderAvatar.Build.rouleur.rawValue))
        #expect(data.subdata(in: 7..<11).withUnsafeBytes { $0.loadUnaligned(as: Float.self) } == 1.05)
        // The frame, cranks and legs grow with the rider; the wheels stay 700c on the road, further apart.
        let pieces = avatar.pieces.map(\.entity)
        #expect(pieces[0].scale.x == 1.05)
        #expect(pieces[3].scale.x == 1.05)
        #expect(pieces[1].scale == SIMD3(repeating: 1))
        #expect(abs(pieces[1].position.y - RiderAvatar.wheelRadius) < 1e-6)
        #expect(abs(pieces[1].position.z - RiderAvatar.rearAxle.z * 1.05) < 1e-6)
    }

    @Test func aGarageLookGoesWithYourRiderAndNotTheBots() {
        let look = WorldLinkTests.garageLook
        let scene = WorldScene(look: look)
        #expect(scene.riders.first?.look == look)
        #expect(scene.riders.dropFirst().allSatisfy { $0.look == nil })
        #expect(scene.avatar.build == .sprinter)
        let data = WorldLink.look(0, look)
        // Type, length, index, design, sponsor, four colours, rim depth, tan walls, hair style.
        #expect(data[0] == WorldLink.Message.look.rawValue)
        #expect(data.count == 5 + 3 + 4 * 12 + 3)
        #expect(data[6] == UInt8(look.design.rawValue) && data[7] == UInt8(look.sponsor.rawValue))
        #expect(data[data.count - 3] == 80 && data[data.count - 2] == 1)
        #expect(data[data.count - 1] == UInt8(RiderLook.HairStyle.tousled.rawValue))
        var bob = look
        bob.hairStyle = .bob
        #expect(WorldLink.look(0, bob).last == UInt8(RiderLook.HairStyle.bob.rawValue))
    }

    /// A rider dressed in the Garage: the engine prints the chosen design and sponsor and fits the chosen wheels.
    static let garageLook = RiderLook(build: .sprinter, skin: .tan, hair: .auburn, jersey: .orange, accent: .navy, design: .chevron,
                                      sponsor: .noordkaap, helmet: .black, lens: .gold, frame: .yellow, fade: .black, rims: .deep,
                                      tanWalls: true, socks: .orange, shoes: .black)

    @Test func tagsCarryEachBotsNameAndWattsPerKg() throws {
        let route = try #require(RouteLibrary.route(id: "polder-loop"))
        let scene = WorldScene()
        scene.update(route: route, distance: 3000, cadence: 85, speed: 8, dt: 1)
        let tags = scene.linkTags
        // One per bot, by their place in the riders; the pack has room for the most a ride carries.
        #expect(!tags.isEmpty && tags.map(\.index) == Array(1...tags.count) && tags.count <= scene.pack.riders.count)
        #expect(!tags.contains { $0.name.isEmpty })
        let data = WorldLink.tags(tags, shown: false)
        #expect(data[0] == WorldLink.Message.tags.rawValue)
        // Shown, count, then index, name and w/kg each.
        #expect(data[5] == 0 && data[6] == UInt8(tags.count) && data[7] == 1)
        #expect(data.count == 7 + tags.reduce(0) { $0 + 1 + 1 + $1.name.utf8.count + 4 })
    }

    @Test func meshesPackTight() {
        var mesh = WorldMesh()
        let a = mesh.vertex([0, 0, 0], [0, 1, 0]), b = mesh.vertex([1, 0, 0], [0, 1, 0]), c = mesh.vertex([0, 0, 1], [0, 1, 0])
        mesh.triangle(a, b, c)
        var writer = WorldLink.Writer()
        writer.mesh(mesh)
        #expect(writer.data.count == 4 + 3 * (3 + 3 + 2) * 4 + 4 + 3 * 4)
    }

    /// The riders the engine is sent stand where ZephyrKit poses them, on the road's curve and inside its edge: a
    /// still at the Koppenberg's corner, as the snapshots pose it.
    @Test func ridersStandWhereTheRoutePosesThem() throws {
        let route = try #require(RouteLibrary.route(id: "koppenberg"))
        let distance = WorldViews.up("koppenberg", 0.6)
        let scene = WorldScene()
        scene.update(route: route, distance: distance, cadence: 85, speed: 8, dt: 1)
        let group = try #require(scene.group)
        for (k, bot) in group.drawn.enumerated() where bot.isOnRoad {
            let pose = route.riderPose(at: bot.distance, lane: bot.lane, laneSpeed: bot.laneSpeed, speed: bot.speed)
            let at = scene.pack.riders[k].avatar.root.position(relativeTo: nil)
            #expect(hypot(Double(at.x) - pose.x, Double(-at.z) - pose.y) < 0.01, "rider \(bot.id)")
        }
    }

    @Test func atmosphereCarriesTheHourAndWeather() {
        let night = Atmosphere(hour: 23, dayOfYear: WorldClock.equinox, weather: .rain, wetness: 1)
        let message = WorldLink.atmosphere(night)
        #expect(message.first == WorldLink.Message.atmosphere.rawValue)
        #expect(message.count == 1 + 4 + 8 * 4 + 1 + 8 * 4)
        let floats = message.subdata(in: 5..<37).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        #expect(floats[0] == 23 && floats[2] < 0 && floats[5] > 0)
        // The moon casts the shadows, the lamps are on and it's raining on wet roads.
        #expect(message[37] == 1)
        let weather = message.subdata(in: 38..<70).withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        #expect(weather[1] == 1 && weather[4] == 1 && weather[5] == 1)
    }
}
