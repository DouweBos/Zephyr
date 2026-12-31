// Ride/Lobby/Challenges/WorldChallengesStore.swift
// Zephyr
//
// The week's community challenges as the server last answered, with the rider's progress signed in; without the
// server, the same seeded week worked out here, with no progress (that's the server's to award).

import Foundation
import Observation
import ZephyrKit

@MainActor
@Observable
final class WorldChallengesStore {
    enum State: Equatable {
        /// Asked, not yet answered: placeholders.
        case loading
        case loaded(WorldChallenges)
        /// The server can't be reached and never answered: the seeded week, no progress.
        case offline(WorldChallenges)
    }

    private(set) var state = State.loading
    /// The challenge being joined, so its button shows progress.
    private(set) var joining: String?

    var challenges: [WorldChallenges.Challenge] {
        switch state {
        case .loading: []
        case .loaded(let answer), .offline(let answer): answer.challenges
        }
    }

    var isOffline: Bool { if case .offline = state { true } else { false } }

    /// One ask; a failure keeps the last answer, or falls back to the seeded week.
    func refresh(now: Date = .now, _ fetch: () async throws -> WorldChallenges) async {
        do {
            state = .loaded(try await fetch())
        } catch is CancellationError {
            return
        } catch {
            if case .loaded = state { return }
            state = .offline(.seeded(at: Int(now.timeIntervalSince1970)))
        }
    }

    /// Joins `id`; the server answers every challenge again with the new count.
    func join(_ id: String, _ send: (String) async throws -> WorldChallenges) async -> Bool {
        joining = id
        defer { joining = nil }
        guard let answer = try? await send(id) else { return false }
        state = .loaded(answer)
        return true
    }

    /// Previews and tests.
    func show(_ state: State) { self.state = state }
}

extension AppSession {
    /// The challenges with the rider's progress signed in, the public ones signed out.
    func refreshChallenges() async {
        let api = training.api ?? account.pushAPI
        let signedIn = isSignedIn
        await worldChallenges.refresh { signedIn ? try await api.challenges() : try await api.worldChallenges() }
    }

    /// Joins a challenge; signed out it asks to sign in first.
    func joinChallenge(_ challenge: WorldChallenges.Challenge) async {
        guard isSignedIn else { return showsSignIn = true }
        let api = training.api ?? account.pushAPI
        if !(await worldChallenges.join(challenge.id) { try await api.joinChallenge(id: $0) }) {
            show("Couldn't join \(challenge.title): Zephyr can't reach its server.")
        }
    }

    /// Rides a Route or Climb of the Week: the route from its start, a climb from just before its foot.
    func rideChallenge(_ challenge: WorldChallenges.Challenge) async {
        guard let id = challenge.routeID, let route = EngineRoutes.route(id: id) else { return }
        guard await readyToRide(route, title: challenge.title) else { return }
        let foot = challenge.segmentID.flatMap { segment in route.segments.first { $0.id == segment }?.startM }
        startZephyrRide(route: route, startM: foot.map { max(0, $0 - 300) })
    }
}

extension WorldChallenges {
    /// The year's end, a Route and a Climb of the Week half-done, for previews and tests.
    static let preview: WorldChallenges = {
        var week = WorldChallenges.seeded(at: 1_798_722_000)
        week.challenges[0].rider = .init(value: 312.4, joined: true)
        week.challenges[1].rider = .init(value: 1, joined: true, completedAt: Date(timeIntervalSince1970: 1_798_600_000))
        week.challenges[2].rider = .init(value: 0, joined: false)
        return week
    }()
}
