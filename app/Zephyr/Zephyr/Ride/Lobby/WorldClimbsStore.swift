// Ride/Lobby/WorldClimbsStore.swift
// Zephyr
//
// Summit Isle's classic climbs as the server last listed them, in its gates' order; before it answers, or without it,
// the ride engine's seeded list (the same data, baked with the level).

import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class WorldClimbsStore {
    private(set) var climbs: [WorldClimb] = []
    private(set) var fromServer = false

    /// One ask; a failure keeps the last answer, else the engine's list.
    func refresh(seeded: () -> [WorldClimb], _ fetch: () async throws -> WorldClimbs) async {
        if climbs.isEmpty { climbs = seeded() }
        do {
            climbs = try await fetch().climbs
            fromServer = true
        } catch {
            return
        }
    }

    /// Previews and tests.
    func show(_ climbs: [WorldClimb]) { self.climbs = climbs }
}

extension AppSession {
    func refreshClimbs() async {
        let api = training.api ?? account.pushAPI
        await worldClimbs.refresh(seeded: EngineRoutes.climbs) { try await api.worldClimbs() }
    }
}

extension WorldClimb {
    /// Alpe d'Huez's figures, for previews.
    static let preview = WorldClimb(segmentID: "alpe-dhuez", routeID: "alpe-dhuez", name: "Alpe d'Huez", side: "from Le Bourg-d'Oisans",
                                    country: "France", lengthKm: 13.8, gainM: 1120, averagePct: 8.1, maxPct: 11.5)
}
