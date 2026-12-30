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
                                      tanWalls: true, socks: .orange, shoes: .black)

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
        #expect(kits.count == 46, "45 drawn riders besides you")
        // Every rider wears a look of their own; only the pacers wear the yoke.
        let pacerSlots = Pacer.ladder(ftp: 250, kg: 72).map(\.slot)
        let yoke = RiderLook.KitDesign.yoke.rawValue
        #expect(kits.dropFirst().allSatisfy { $0["look"] != nil })
        #expect(kits.dropFirst().filter { ($0["look"] as? [String: Any])?["design"] as? Int == yoke }.map { $0["index"] as? Int }
            == pacerSlots)
        #expect(kits.dropFirst().allSatisfy { ($0["frameScale"] as? Double ?? 0) > 0.9 })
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
