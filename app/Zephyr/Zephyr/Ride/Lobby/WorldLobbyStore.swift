// Ride/Lobby/WorldLobbyStore.swift
// Zephyr
//
// Who rides on Aeolia now, as the server last answered: asked as the lobby opens and once a minute while it shows,
// the last answer kept so a failed refresh never empties the lobby.

import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class WorldLobbyStore {
    enum State: Equatable {
        /// Asked, not yet answered: placeholders, never a count of 0.
        case loading
        case loaded(WorldLobby)
        /// Never answered: the server can't be reached.
        case offline
    }

    private(set) var state = State.loading

    var lobby: WorldLobby? {
        if case .loaded(let lobby) = state { lobby } else { nil }
    }

    /// One ask; a failure keeps the last answer.
    func refresh(_ fetch: () async throws -> WorldLobby) async {
        do {
            state = .loaded(try await fetch())
        } catch is CancellationError {
            return
        } catch {
            if lobby == nil { state = .offline }
        }
    }

    /// Asks now and then every minute until cancelled, as the lobby's `.task` does.
    func follow(_ fetch: @escaping () async throws -> WorldLobby) async {
        while !Task.isCancelled {
            await refresh(fetch)
            try? await Task.sleep(for: .seconds(60))
        }
    }

    /// Previews and snapshot tests.
    func show(_ state: State) { self.state = state }
}

extension AppSession {
    /// The lobby from the server, signed in or out: it's public.
    func followWorldLobby() async {
        let api = training.api ?? account.pushAPI
        await worldLobby.follow { try await api.lobby() }
    }
}

extension WorldLobby {
    /// A quiet evening on Aeolia, for previews and tests.
    static let preview: WorldLobby = {
        let at = 1_800_000_000
        let names: [(String, String)] = [("Lena Ostrow", "DE"), ("Kenji Morita", "JP"), ("Ines Duarte", "PT"), ("Sami Laine", "FI"),
                                         ("Ada Mensah", "GH"), ("Tom Byrne", "IE"), ("Rosa Lindqvist", "SE"), ("Luca Ferri", "IT")]
        let routes = ["polder-ring", "harbour-loop", "ridgeway", "windmill-run", "lighthouse-loop", "col-du-vent"]
        var riders = names.enumerated().map { k, person in
            WorldLobby.Rider(id: 100 + k, name: person.0, country: person.1, wattsPerKg: 2 + Double(k) * 0.3, kit: k * 2,
                             routeID: routes[k % routes.count], onAt: at - k * 300, offAt: at + 3_600)
        }
        for k in 0..<52 {
            riders.append(WorldLobby.Rider(id: 200 + k, name: "Rider \(k)", country: "NL", wattsPerKg: 2.5, kit: k, routeID: routes[k % 6],
                                           onAt: at - 4_000, offAt: at + 3_600, leader: 900 + k % 6))
        }
        let pacers = ZephyrKit.Pacer.preview.map { WorldLobby.Pacer(id: $0.id, name: $0.name, routeID: $0.routeID) }
        return WorldLobby(at: at, riding: 148, pacers: pacers, riders: riders)
    }()
}
