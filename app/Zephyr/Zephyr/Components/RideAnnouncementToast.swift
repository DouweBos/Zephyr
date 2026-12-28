// Components/RideAnnouncementToast.swift
// Zephyr
//
// A calm line at the top of the ride's HUD: the race round you in a free ride (an attack, the break, a sprint, a KOM
// line), or a new level or badge in any ride.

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
        case .attack, .breakaway, .caught, .levelUp, .badge: nil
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
        RideAnnouncementToast(announcement: .init(kind: .levelUp, message: "Level 11: Gold mirror lenses unlocked"))
        RideAnnouncementToast(announcement: .init(kind: .badge, message: "Route badge: Polder Ring"))
    }
    .padding()
    .background(Theme.World.sky)
}
