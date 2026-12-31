// Ride/HUD/ZephyrRideSession+Group.swift
// Zephyr
//
// What the HUD's group card needs beyond the standings: each rider's kit colour as the world dresses their slot, and a
// thumbs-up for any world rider in one click.

import SwiftUI
import ZephyrKit

extension RiderKits {
    /// The jersey the world dresses slot `k` in: the pacers, last, in their own colour; the rest in their curated kit.
    static func jersey(slot k: Int) -> Color {
        let pacer = k - (bots - pacers)
        return Theme.World.kit(pacer >= 0 ? RiderLook.pacer(pacer).jersey : RiderLook.worldKit(k).jersey)
    }
}

extension ZephyrRideSession {
    /// Kit colours by rider id: the drawn riders by their slot, you in your Garage jersey.
    var kitColours: [Int: Color] {
        var colours: [Int: Color] = [:]
        for (slot, rider) in riders.enumerated() {
            if let rider { colours[rider.id] = RiderKits.jersey(slot: slot) }
        }
        if let you = standings.first(where: \.isYou) { colours[you.id] = Theme.World.kit(profile.riderLook.jersey) }
        return colours
    }

    /// A thumbs-up to any world rider round you; the HUD says it. None in an event, whose field isn't the world's.
    var canGiveThumbsUp: Bool { event == nil }

    func thumbsUp(to rider: Int) {
        guard canGiveThumbsUp else { return }
        command(["do": "thumbsUp", "id": rider])
    }
}
