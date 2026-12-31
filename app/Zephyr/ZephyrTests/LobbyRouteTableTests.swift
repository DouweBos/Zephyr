import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// The lobby's route table: every route with its figures, sorted by a column and filtered by world and by done.
@MainActor
struct LobbyRouteTableTests {
    private func rows() throws -> [RouteTableRow] {
        let polder = try #require(EngineRoutes.route(id: "polder-loop"))
        let col = try #require(EngineRoutes.route(id: "col-du-vent"))
        let crit = try #require(EngineRoutes.route(id: "harbour-crit"))
        let alpe = try #require(EngineRoutes.route(id: "alpe-dhuez"))
        return [
            RouteTableRow(route: polder, world: .aeolia, minutes: 32, done: true),
            RouteTableRow(route: col, world: .aeolia, minutes: 75, done: false),
            RouteTableRow(route: crit, world: .aeolia, minutes: 7, done: true),
            RouteTableRow(route: alpe, world: .classicClimbs, minutes: 150, done: false),
        ]
    }

    @Test func theTableSortsByEachColumnAndFlipsOnASecondPick() throws {
        var query = RouteTableQuery()
        #expect(query.apply(try rows()).map(\.id) == ["alpe-dhuez", "col-du-vent", "harbour-crit", "polder-loop"])
        query.sort(by: .distance)
        #expect(query.apply(try rows()).first?.id == "harbour-crit")
        query.sort(by: .distance)
        #expect(query.apply(try rows()).first?.id == "alpe-dhuez")
        query.sort(by: .climbing)
        #expect(query.ascending)
        #expect(query.apply(try rows()).last?.id == "alpe-dhuez")
        query.sort(by: .time)
        #expect(query.apply(try rows()).map(\.minutes) == [7, 32, 75, 150])
    }

    @Test func theTableFiltersByWorldAndByDone() throws {
        var query = RouteTableQuery(world: .classicClimbs)
        #expect(query.apply(try rows()).map(\.id) == ["alpe-dhuez"])
        query = RouteTableQuery(done: .done)
        #expect(query.apply(try rows()).map(\.id) == ["harbour-crit", "polder-loop"])
        query = RouteTableQuery(world: .aeolia, done: .notDone)
        #expect(query.apply(try rows()).map(\.id) == ["col-du-vent"])
    }

    @Test func difficultyRisesWithClimbingPerKilometreAndLength() {
        #expect(RouteTableRow.difficulty(lengthM: 20_000, gainM: 40) == 1)
        #expect(RouteTableRow.difficulty(lengthM: 20_000, gainM: 250) == 3)
        #expect(RouteTableRow.difficulty(lengthM: 30_000, gainM: 900) == 5)
        #expect(RouteTableRow.difficulty(lengthM: 90_000, gainM: 400) == 2)
    }

    @Test func everyRouteTheLobbyOffersIsARow() {
        let app = AppSession.preview()
        let rows = app.routeTableRows()
        #expect(rows.count == EngineRoutes.aeolia.count + EngineRoutes.classics.count + app.importedRoutes.routes.count)
        #expect(Set(rows.map(\.world)).isSuperset(of: [.aeolia, .classicClimbs]))
        #expect(rows.allSatisfy { $0.minutes > 0 })
    }
}
