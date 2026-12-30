import Foundation
import RealityKit
import simd
import Testing
import ZephyrKit
@testable import Zephyr

/// The messages to Zephyr World, and recordings of the snapshot views for it to replay: written to
/// `build/snapshots/world-godot/` and rendered by `world/tools/render-recordings.sh`.
@MainActor
@Suite(.serialized)
struct WorldLinkTests {
    static let folder = SnapshotWriter.folder.deletingLastPathComponent().appendingPathComponent("world-godot")

    @Test func messagesCarryTheirTypeAndLength() {
        let hello = WorldLink.hello()
        #expect(hello.first == WorldLink.Message.hello.rawValue)
        #expect(hello.count == 1 + 4 + 8 + 12)
        let remove = WorldLink.tileRemove(TileKey(level: 2, x: -3, y: 4))
        #expect(remove.count == 1 + 4 + 9)
        #expect(remove[5] == 2)
    }

    @Test func aTileLeftBehindStaysUntilItsGroundIsCovered() {
        // Down the Downs Road towards Windmill Corner, one near tile on: the level-1 tile there gives way to level 0.
        let before = TileKey.wanted(around: -5900, 2750), after = TileKey.wanted(around: -5900 - 256, 2750)
        let leaving = before.subtracting(after)
        #expect(leaving.contains { $0.level == 1 })
        // Only the old ring is in: nothing over the new ground may go yet.
        for key in leaving where after.contains(where: { $0.overlaps(key) }) {
            #expect(!TileKey.canDrop(key, wanted: after, delivered: before), "\(key) would leave a hole")
        }
        // With everything new in, every tile left behind goes.
        for key in leaving { #expect(TileKey.canDrop(key, wanted: after, delivered: before.union(after))) }
        #expect(!after.contains { TileKey.canDrop($0, wanted: after, delivered: after) })
    }

    #if os(macOS)
    @Test func aStalledRendererGivesWayToTheFlatRideView() {
        // Still building tiles past 90 s: it waits; quiet for 15 s, or not ready by 4 minutes: the flat ride view.
        #expect(!ZephyrWorld.hasStalled(sinceProgress: .seconds(40), sinceStart: .seconds(60)))
        #expect(!ZephyrWorld.hasStalled(sinceProgress: .seconds(2), sinceStart: .seconds(120)))
        #expect(ZephyrWorld.hasStalled(sinceProgress: .seconds(15), sinceStart: .seconds(95)))
        #expect(ZephyrWorld.hasStalled(sinceProgress: .seconds(1), sinceStart: .seconds(240)))
    }
    #endif

    @Test func viewAndSurfaceRoundTrip() {
        let view = WorldLink.view(width: 1280, height: 720, scale: 2)
        #expect(view.first == WorldLink.Message.view.rawValue)
        #expect(view.count == 1 + 4 + 12)
        // A surface reply as the renderer frames it, followed by half of the next one.
        var buffer = Data([1, 4, 0, 0, 0, 0x2A, 0, 0, 0, 1, 4])
        let replies = WorldLink.replies(&buffer)
        #expect(replies.count == 1)
        #expect(replies.first?.0 == .surface)
        #expect(replies.first?.1.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) } == 42)
        #expect(buffer == Data([1, 4]))
    }

    @Test func repliesTellTheLoadingStages() {
        var buffer = Data([2, 1, 0, 0, 0, 1, 3, 4, 0, 0, 0, 12, 0, 0, 0, 4, 0, 0, 0, 0])
        let replies = WorldLink.replies(&buffer)
        #expect(replies.map(\.0) == [.dressing, .progress, .ready])
        #expect(replies[0].1 == Data([1]))
        #expect(replies[1].1.withUnsafeBytes { $0.loadUnaligned(as: UInt32.self) } == 12)
        #expect(buffer.isEmpty)
    }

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

    /// A rider dressed in the Garage: Zephyr World prints the chosen design and sponsor and fits the chosen wheels.
    static let garageLook = RiderLook(build: .sprinter, skin: .tan, hair: .auburn, jersey: .orange, accent: .navy, design: .chevron,
                                      sponsor: .noordkaap, helmet: .black, lens: .gold, frame: .yellow, fade: .black, rims: .deep,
                                      tanWalls: true, socks: .orange, shoes: .black)

    @Test func garageRecording() throws {
        let route = try #require(RouteLibrary.route(id: "polder-loop"))
        let scene = WorldScene(look: Self.garageLook)
        scene.cameraMode = .side
        scene.update(route: route, distance: 3000, cadence: 85, speed: 8, dt: 1)
        try write(scene, around: route.position(at: 3000), name: "garage-rider")
    }

    /// Each hair style on the Garage's rider, side on, to look at in Zephyr World.
    @Test(.enabled(if: recordsWorld), arguments: RiderLook.HairStyle.allCases)
    func hairStyleRecordings(style: RiderLook.HairStyle) throws {
        let route = try #require(RouteLibrary.route(id: "polder-loop"))
        var look = Self.garageLook
        look.hairStyle = style
        let scene = WorldScene(look: look)
        scene.cameraMode = .side
        scene.update(route: route, distance: 3000, cadence: 85, speed: 8, dt: 1)
        try write(scene, around: route.position(at: 3000), name: "garage-hair-\(style)")
    }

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

    /// The group ahead with their names over them, as Zephyr World draws them from the chase camera.
    @Test func nameTagsRecording() throws {
        let route = try #require(RouteLibrary.route(id: "polder-loop"))
        let scene = WorldScene()
        scene.update(route: route, distance: 3000, cadence: 85, speed: 8, dt: 1)
        try write(scene, around: route.position(at: 3000), name: "name-tags", tags: true)
    }

    @Test func meshesPackTight() {
        var mesh = WorldMesh()
        let a = mesh.vertex([0, 0, 0], [0, 1, 0]), b = mesh.vertex([1, 0, 0], [0, 1, 0]), c = mesh.vertex([0, 0, 1], [0, 1, 0])
        mesh.triangle(a, b, c)
        var writer = WorldLink.Writer()
        writer.mesh(mesh)
        #expect(writer.data.count == 4 + 3 * (3 + 3 + 2) * 4 + 4 + 3 * 4)
    }

    @Test func sceneryRecordsWhatItPlaces() throws {
        let here = try #require(RouteLibrary.route(id: "beech-hills")).position(at: 6000)
        let key = TileKey(level: 0, x: Int(floor(here.x / 256)), y: Int(floor(here.y / 256)))
        let scenery = Scenery.scatter(key, map: .aeolia)
        #expect(!scenery.instances.isEmpty)
        for instance in scenery.instances {
            let p = instance.transform.columns.3
            #expect(Double(p.x) >= key.minX - 40 && Double(p.x) < key.minX + key.size + 40)
        }
    }

    @Test func riversAndTheLakeComeWithTheirTiles() throws {
        // The River Aeol below Market Square, and the middle of the Stillmere.
        for (x, y) in [(100.0, -3600.0), (2500.0, 1400.0)] {
            let level = try #require(IslandTerrain.waterLevel(x: x, y: y))
            let tile = TerrainTiles.build(TileKey(level: 0, x: Int(floor(x / 256)), y: Int(floor(y / 256))))
            func distance(_ p: SIMD3<Float>) -> Double { hypot(Double(p.x) - x, Double(-p.z) - y) }
            let surface = try #require(tile.water.positions.min { distance($0) < distance($1) })
            #expect(abs(Double(surface.y) - level) < 0.5)
            #expect(WorldMap.aeolia.height(x: x, y: y) < level - 0.3, "the bed lies under the water")
        }
        let dry = try #require(WorldMap.aeolia.junction("col"))
        #expect(TerrainTiles.build(TileKey(level: 0, x: Int(floor(dry.x / 256)), y: Int(floor(dry.y / 256)))).water.isEmpty)
    }

    @Test(.enabled(if: recordsWorld), arguments: WorldViews.views.filter { view in
        !WorldViews.climbViews.contains { $0.name == view.name }
    }.map(\.name))
    func recording(name: String) throws {
        try record(name)
    }

    @Test(.enabled(if: recordsWorld), arguments: WorldViews.climbViews.map(\.name))
    func climbRecording(name: String) throws {
        try record(name)
    }

    /// Just the views named in `TEST_RUNNER_ZEPHYR_WORLD_VIEWS` (comma-separated), so a look at a few costs a few.
    @Test(.enabled(if: recordsWorld && !chosenViews.isEmpty)) func chosenRecordings() throws {
        for name in Self.chosenViews { try record(name) }
    }

    static let chosenViews = ProcessInfo.processInfo.environment["ZEPHYR_WORLD_VIEWS"]?.split(separator: ",").map(String.init) ?? []

    /// A rider of the group 1.4 m behind yours in your wheel, between you and the chase camera: Zephyr World fades them.
    @Test(.enabled(if: recordsWorld)) func packCloseRecording() throws {
        let route = try #require(RouteLibrary.route(id: "polder-loop"))
        let distance = 3000.0
        let probe = GroupRide(yourKg: 72, yourFTP: 250, at: 0)
        let wheel = try #require(probe.bots.filter { $0.role == .group && $0.isOnRoad }.min { abs($0.lane - GroupRide.yourLane) < abs($1.lane - GroupRide.yourLane) })
        let group = GroupRide(yourKg: 72, yourFTP: 250, at: distance - 1.4 - wheel.distance)
        let scene = WorldScene()
        scene.update(route: route, distance: distance, cadence: 85, speed: 8, group: group, dt: 1)
        try write(scene, around: route.position(at: distance), name: "pack-close")
    }

    /// The riders Zephyr World is sent stand where ZephyrKit poses them, on the road's curve and inside its edge: a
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

    /// Each time of day and weather as a recording of its one message, for `--atmosphere=` over a view's replay.
    static let atmospheres: [(String, Atmosphere)] = {
        func at(_ clock: WorldClock, _ weather: WeatherConditions, wet: Double = 0) -> Atmosphere {
            Atmosphere(hour: clock.fixedHour ?? 16, dayOfYear: WorldClock.equinox, weather: weather, wetness: wet)
        }
        return [("dawn", at(.dawn, .clear)), ("midday", at(.midday, .clear)), ("afternoon", at(.afternoon, .clear)),
                ("golden", at(.goldenHour, .clear)), ("dusk", at(.dusk, .clear)), ("night", at(.night, .clear)),
                ("cloudy", at(.afternoon, .cloudy)), ("overcast", at(.afternoon, .overcast)), ("fog", at(.morning, .fog)),
                ("rain", at(.afternoon, .rain, wet: 1)), ("night-rain", at(.night, .rain, wet: 1))]
    }()

    @Test func atmosphereRecordings() throws {
        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        for (name, atmosphere) in Self.atmospheres {
            try WorldLink.atmosphere(atmosphere).write(to: Self.folder.appendingPathComponent("atmosphere-\(name).zwl"))
        }
    }

    func record(_ name: String) throws {
        let view = try #require(WorldViews.views.first { $0.name == name })
        let route = try #require(RouteLibrary.route(id: view.route))
        let scene = WorldScene()
        scene.cameraMode = view.camera
        scene.update(route: route, distance: view.distance, cadence: 85, speed: 8, dt: 1)
        try write(scene, around: route.position(at: view.distance), name: name)
    }

    private func write(_ scene: WorldScene, around here: RoutePosition, name: String, tags: Bool = false) throws {
        var data = WorldLink.hello()
        WorldLink.models.forEach { data += $0 }
        data += WorldLink.landCover()
        for (k, rider) in scene.riders.enumerated() {
            if let look = rider.look { data += WorldLink.look(k, look) }
            data += WorldLink.rider(k, rider)
        }
        for key in TileKey.wanted(around: here.x, here.y).sorted(by: { $0.level > $1.level }) {
            data += WorldLink.tile(TerrainTiles.build(key))
        }
        data += WorldLink.frame(scene.linkFrame)
        if tags { data += WorldLink.tags(scene.linkTags, shown: true) }
        try Self.save(data, name: name)
    }

    /// Recordings carry their tiles, ~100 MB each even gzipped, so only runs with ZEPHYR_WORLD_RECORD=1 write them
    /// (`TEST_RUNNER_ZEPHYR_WORLD_RECORD=1 xcodebuild … test`).
    static let recordsWorld = ProcessInfo.processInfo.environment["ZEPHYR_WORLD_RECORD"] == "1"

    /// As `<name>.zwl.gz`, which world_view.gd replays as is.
    static func save(_ data: Data, name: String) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("\(name).zwl")
        try data.write(to: file)
        let gzip = Process()
        gzip.executableURL = URL(fileURLWithPath: "/usr/bin/gzip")
        gzip.arguments = ["-1", "-f", file.path]
        try gzip.run()
        gzip.waitUntilExit()
        #expect(gzip.terminationStatus == 0)
    }
}
