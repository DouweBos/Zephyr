import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// Zephyr Ride's lobby: who's riding from the server's lobby, placeholders until it answers, and what it opens on.
@MainActor
struct LobbyTests {
    struct Offline: Error {}

    @Test func theLobbyShowsPlaceholdersUntilTheServerAnswers() async {
        let store = WorldLobbyStore()
        #expect(store.state == .loading)
        #expect(store.lobby == nil)
        await store.refresh { .preview }
        #expect(store.lobby?.riding == 148)
        // A failed refresh keeps the last answer rather than emptying the lobby.
        await store.refresh { throw Offline() }
        #expect(store.lobby?.riding == 148)
    }

    @Test func anUnreachableServerLeavesTheLobbyOffline() async {
        let store = WorldLobbyStore()
        await store.refresh { throw Offline() }
        #expect(store.state == .offline)
    }

    @Test func aPacersGroupIsTheRidersFollowingIt() throws {
        let lobby = WorldLobby.preview
        let pacer = try #require(Pacer.preview.first)
        let following = lobby.riders.filter { $0.leader == pacer.id }.count
        #expect(following > 0)
        #expect(lobby.groupSize(pacerID: pacer.id, name: pacer.name) == following)
        #expect(lobby.latest(6).allSatisfy { $0.leader == nil })
    }

    @Test func aWaitingWorkoutOpensOnTheWorkoutTile() throws {
        let template = try #require(WorkoutLibrary.families.first { $0.category == .threshold })
        let model = LobbyModel(pacers: Pacer.preview, workout: (template, nil), fallbackWorkout: nil)
        #expect(model.mode == .workout)
        #expect(model.selection == .workout(template, nil))
    }

    @Test func withoutOneThePacerTileOpensOnAnEndurancePacer() throws {
        let model = LobbyModel(pacers: Pacer.preview, workout: nil, fallbackWorkout: nil)
        #expect(model.mode == .pacer)
        let endurance = try #require(Pacer.preview.first { $0.zone == "Endurance" })
        #expect(model.selection == .pacer(endurance))
        // Each tile keeps its own pick.
        model.pick(.freeRide)
        #expect(model.selection == .roam(fromMarketSquare: false))
        let route = try #require(EngineRoutes.route(id: "polder-loop"))
        model.select(.route(route))
        model.pick(.pacer)
        model.pick(.freeRide)
        #expect(model.selection == .route(route))
    }
}
