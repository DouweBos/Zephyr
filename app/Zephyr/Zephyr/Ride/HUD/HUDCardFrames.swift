// Ride/HUD/HUDCardFrames.swift
// Zephyr
//
// Each HUD card's frame in the ride screen's space, so tests can prove no two cards overlap at any size.

import SwiftUI

struct HUDCardFrames: PreferenceKey {
    static let space = "rideHUD"
    static let defaultValue: [String: CGRect] = [:]

    static func reduce(value: inout [String: CGRect], nextValue: () -> [String: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// Reports this card's frame under `id` in the `HUDCardFrames.space` coordinate space.
    func hudCard(_ id: String) -> some View {
        background {
            GeometryReader { proxy in
                Color.clear.preference(key: HUDCardFrames.self, value: [id: proxy.frame(in: .named(HUDCardFrames.space))])
            }
        }
    }
}
