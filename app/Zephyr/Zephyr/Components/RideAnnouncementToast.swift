// Components/RideAnnouncementToast.swift
// Zephyr
//
// A calm line at the top of a free ride's HUD about the race round you: an attack, the break, a sprint, a KOM line.

import SwiftUI
import ZephyrKit

struct RideAnnouncementToast: View {
    let announcement: RideAnnouncement

    var body: some View {
        GlassToast(symbol: announcement.symbol, message: announcement.message, tone: tone)
            .frame(maxWidth: 420)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.updatesFrequently)
    }

    /// Climbs and sprints in their segment colours; the group's moves in the accent.
    private var tone: Banner.Tone? {
        switch announcement.kind {
        case .kom: .negative
        case .sprint: .positive
        case .attack, .breakaway, .caught: nil
        }
    }
}

#Preview("Ride announcements") {
    VStack(spacing: Theme.Spacing.md) {
        RideAnnouncementToast(announcement: .init(kind: .attack, message: "Mara Kessel attacks"))
        RideAnnouncementToast(announcement: .init(kind: .breakaway, message: "Joost Verhagen and Ines Duarte go up the road"))
        RideAnnouncementToast(announcement: .init(kind: .caught, message: "The break is caught"))
        RideAnnouncementToast(announcement: .init(kind: .sprint, message: "Sprint on: Havenmouth Sprint"))
        RideAnnouncementToast(announcement: .init(kind: .kom, message: "KOM line in 450 m: Beacon Hill"))
    }
    .padding()
    .background(Theme.World.sky)
}
