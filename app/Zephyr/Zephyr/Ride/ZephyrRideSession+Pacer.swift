// Ride/ZephyrRideSession+Pacer.swift
// Zephyr
//
// The world's riders as an online lobby's: the backend's lobby asked once a minute and handed to the engine, which
// moves its riders between (and works out the same lobby itself offline); a thumbs-up given back goes to the backend,
// which now and then answers with one from that rider.

import Foundation
import ZephyrKit

/// The backend's side of the lobby, as the app wires it to the ride.
struct WorldLobbyLink {
    var lobby: () async -> Data?
    var kudos: (Int) async -> KudosBack?
}

extension ZephyrRideSession {
    /// How often the backend's lobby is asked for.
    static let lobbyEvery: Duration = .seconds(60)

    /// Asks the backend for the lobby from now until the ride ends; nothing for an event, which has no world riders.
    func followLobby(_ link: WorldLobbyLink) {
        lobbyLink = link
        guard event == nil else { return }
        lobbyTask?.cancel()
        lobbyTask = Task { [weak self] in
            // The engine places the world's riders once their routes are in; the first lobby follows shortly.
            try? await Task.sleep(for: .seconds(5))
            while !Task.isCancelled {
                guard let self, self.phase != .finished else { return }
                if let data = await link.lobby(), let lobby = try? JSONSerialization.jsonObject(with: data) {
                    self.command(["do": "lobby", "lobby": lobby])
                }
                try? await Task.sleep(for: Self.lobbyEvery)
            }
        }
    }

    /// Gives the rider whose thumbs-up is showing one back (T, or the line's button); the backend may answer.
    func thumbBack() {
        guard let announcement, announcement.canThumbBack, let rider = announcement.rider else { return }
        command(["do": "thumbsUp", "id": rider])
        guard let link = lobbyLink else { return }
        Task { [weak self] in
            guard let back = await link.kudos(rider) else { return }
            try? await Task.sleep(for: .seconds(back.inSeconds))
            self?.command(["do": "kudosFrom", "id": back.id])
        }
    }
}
