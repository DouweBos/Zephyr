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

    @Test func theStillmeresShoreIsMarkedAlongLakesideRoad() throws {
        let road = try #require(WorldMap.aeolia.roads.first { $0.name == "Lakeside Road" })
        let middle = road.samples[road.samples.count / 2]
        #expect(cover.lakeshore(x: middle.x, y: middle.y) > 0.9, "the road runs on the open shore")
        #expect(cover.lakeshore(x: 0, y: -2500) == 0, "Market Square is nowhere near it")
    }

    @Test func harboursArePavedBehindTheirQuays() throws {
        let map = WorldMap.aeolia
        for id in ["havenmouth", "quay", "north-bay"] {
            let town = try #require(map.junction(id))
            // Somewhere round the town, just behind the wall where the apron runs.
            var paved = 0.0
            for a in stride(from: 0.0, to: 2 * Double.pi, by: Double.pi / 36) {
                for r in stride(from: 40.0, to: 400.0, by: 40.0) {
                    paved = max(paved, cover.quayside(x: town.x + cos(a) * r, y: town.y + sin(a) * r))
                }
            }
            #expect(paved > 0.5, "\(id)'s quayside")
        }
        #expect(cover.quayside(x: 0, y: -2500) == 0, "no paving in Market Square's fields")
    }
}
