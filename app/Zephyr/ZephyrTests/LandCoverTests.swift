import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// The land cover Zephyr World paints its ground from carries each region where its scenery grows.
struct LandCoverTests {
    private let cover = LandCover.aeolia

    @Test func eachRegionPaintsItsGround() throws {
        #expect(cover.weight(.vineyard, x: 4500, y: -5500) > 0.6, "soil between the vines")
        #expect(cover.weight(.dunes, x: -6500, y: 7600) > 0.6, "sand on the dunes")
        #expect(cover.weight(.heath, x: 500, y: 4600) > 0.6, "heather on the Ridgeway")
        let road = try #require(WorldMap.aeolia.roads.first { $0.name == "Saltmarsh Lane" })
        let deck = try #require(road.surfaces.first { $0.surface == .boardwalk })
        let mid = road.samples[Int((deck.startM + deck.endM) / 2 / Route.spacing)]
        #expect(cover.weight(.marsh, x: mid.x, y: mid.y) > 0.6, "peat and reed round the boardwalk")
        #expect(cover.weight(.dunes, x: -3500, y: 500) < 0.1, "the Downs stay grass")
    }

    @Test func itGoesOverTheLinkWhole() throws {
        let message = WorldLink.landCover(cover)
        #expect(message.first == WorldLink.Message.landCover.rawValue)
        #expect(message.count == 5 + 20 + cover.width * cover.height * 8)
    }

    @Test func theSeaCliffsAreMarkedForRock() throws {
        let light = try #require(Landmark.aeolia.first { $0.kind == .lighthouse })
        #expect(cover.seaCliff(x: light.x, y: light.y - 50) > 0.8, "the cliff under the lighthouse")
        #expect(cover.seaCliff(x: -10_900, y: -5600) == 0, "the polder's dyke is no cliff")
        #expect(cover.seaCliff(x: 0, y: -2500) == 0, "Market Square is inland")
    }

    @Test func theStillmeresShoreIsMarkedAlongLakesideRoad() throws {
        let road = try #require(WorldMap.aeolia.roads.first { $0.name == "Lakeside Road" })
        let middle = road.samples[road.samples.count / 2]
        #expect(cover.lakeshore(x: middle.x, y: middle.y) > 0.9, "the road runs on the open shore")
        #expect(cover.lakeshore(x: 0, y: -2500) == 0, "Market Square is nowhere near it")
    }
}
