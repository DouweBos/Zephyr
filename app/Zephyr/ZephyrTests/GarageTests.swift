import AppKit
import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// The Garage: a choice saves to the profile (which syncs) without re-planning, dresses the rider in the kits the ride
/// engine paints, and its options render to `build/snapshots/world/` (`garage-options`). The stage itself is the
/// engine's, which hosted tests don't draw.
@MainActor
@Suite(.serialized)
struct GarageTests {
    static let garageLook = RiderLook(build: .sprinter, skin: .tan, hair: .auburn, jersey: .orange, accent: .navy, design: .chevron,
                                      sponsor: .noordkaap, helmet: .black, lens: .gold, frame: .yellow, fade: .black, rims: .deep,
                                      tanWalls: true, socks: .orange, shoes: .black, gloves: .yellow, bike: "gale")

    @Test func aChoiceSavesToTheProfileWithoutReplanning() async {
        let app = AppSession.mock()
        let plan = app.training.plan
        await app.training.updateLook(Self.garageLook)
        #expect(app.training.profile.look == Self.garageLook)
        #expect(app.training.plan == plan)
    }

    @Test func theLookDressesTheRiderAndThePacersWearTheirLooks() throws {
        let rgb = { (color: Color) -> [Double] in
            let c = color.resolve(in: EnvironmentValues())
            return [c.red, c.green, c.blue].map { Double($0) }
        }
        let kits = try #require(try JSONSerialization.jsonObject(with: Data(RiderKits.all(look: Self.garageLook).utf8)) as? [[String: Any]])
        #expect(kits.count == RiderKits.bots + 1)
        let you = kits[0]
        #expect(you["build"] as? Int == RiderLook.Build.sprinter.rawValue)
        #expect((you["jersey"] as? [Double]).map { zip($0, rgb(Theme.World.kit(.orange))).allSatisfy { abs($0 - $1) < 1e-4 } } == true)
        #expect((you["look"] as? [String: Any])?["design"] as? Int == RiderLook.KitDesign.chevron.rawValue)
        #expect((you["look"] as? [String: Any])?["frameModel"] as? Int == 2)
        #expect((you["gloves"] as? [Double]).map { zip($0, rgb(Theme.World.kit(.yellow))).allSatisfy { abs($0 - $1) < 1e-4 } } == true)
        #expect(kits.count == 46, "45 drawn riders besides you")
        // Every rider wears a look of their own; only the pacers wear the yoke.
        let pacerSlots = Pacer.ladder(ftp: 250, kg: 72).map(\.slot)
        let yoke = RiderLook.KitDesign.yoke.rawValue
        #expect(kits.dropFirst().allSatisfy { $0["look"] != nil })
        #expect(kits.dropFirst().filter { ($0["look"] as? [String: Any])?["design"] as? Int == yoke }.map { $0["index"] as? Int }
            == pacerSlots)
        #expect(kits.dropFirst().allSatisfy { ($0["frameScale"] as? Double ?? 0) > 0.9 })
    }

    @Test func theShopShowsStarsStagesAndPrices() async throws {
        let shop = GarageShop.preview
        let gale = try #require(shop.item("gale"))
        #expect(gale.aeroStars == 4 && gale.weightStars == 1.5)
        #expect(gale.stage?.number == 3 && gale.stage?.next == "−0.001 m² CdA")
        #expect(shop.refusal(gale, level: 8) == nil, "owned")
        #expect(shop.refusal(try #require(shop.item("climb30")), level: 8) == nil)
        #expect(shop.refusal(try #require(shop.item("climb30")), level: 3) == "Level 4")
        #expect(shop.refusal(try #require(shop.item("deep80")), level: 8) == "\(3_150.formatted()) more drops")
        #expect(shop.unowned(.hoops)?.price == 12_000)
        // The mock's server answers the shop: the standard bike owned and free, the rest for sale.
        let app = AppSession.mock()
        await app.training.refresh()
        let served = try #require(app.training.garageShop)
        #expect(served.item("allround")?.owned == true && served.item("carbon50")?.owned == true)
        #expect(served.item("gale")?.owned == false && served.item("gale")?.price == 40_000)
        #expect(served.frames.count == 4 && served.wheels.count == 4, "the gravel frame beside the three road frames")
    }

    @Test func theRideTakesTheChosenBikesNumbers() throws {
        let shop = GarageShop.preview
        let bike = try #require(shop.rideBike(RiderLook(bike: "gale", wheels: "carbon50")))
        #expect(bike.frame == "gale" && bike.wheels == "carbon50")
        #expect(abs(bike.cdaDelta - -0.009) < 1e-9 && abs(bike.kg - 8.4) < 1e-9)
        // A wheelset not bought rides the standard one.
        #expect(shop.rideBike(RiderLook(bike: "ascent", wheels: "deep80"))?.claim == Activity.Bike(frame: "allround", wheels: "carbon50"))
        let setup = ZephyrRideSession.setup(route: try #require(EngineRoutes.route(id: "polder-loop")), startM: 0, ftp: 250,
                                            profile: Fixtures.athlete, day: .now, bike: bike)
        let sent = try #require(setup["bike"] as? [String: Any])
        #expect(sent["cdaDelta"] as? Double == bike.cdaDelta && sent["kg"] as? Double == bike.kg && sent["tyres"] as? String == "road")
        #expect(ZephyrRideSession.setup(route: try #require(EngineRoutes.route(id: "polder-loop")), startM: 0, ftp: 250,
                                        profile: Fixtures.athlete, day: .now)["bike"] == nil)
    }

    @Test func theShopRenders() throws {
        let view = GarageOptions(look: RiderLook(bike: "gale"), progression: Progression.empty.with(shop: .preview)) { _ in }
        let host = NSHostingView(rootView: view.environment(\.colorScheme, .light))
        host.frame = CGRect(x: 0, y: 0, width: 380, height: 2400)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now.addingTimeInterval(0.3))
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try SnapshotWriter.save(try #require(bitmap.cgImage), name: "garage-shop")
    }

    @Test func theOptionsRender() throws {
        let view = GarageOptions(look: Self.garageLook) { _ in }
        let host = NSHostingView(rootView: view.environment(\.colorScheme, .light))
        host.frame = CGRect(x: 0, y: 0, width: 380, height: 1500)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now.addingTimeInterval(0.3))
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try SnapshotWriter.save(try #require(bitmap.cgImage), name: "garage-options")
    }
}
