// Components/RideAnnouncementToast.swift
// Zephyr
//
// A calm line at the top of the ride's HUD: the race round you in a free ride (an attack, the break, a sprint, a KOM
// line, riders joining or leaving your pacer's group), a new level or badge in any ride, and thumbs-ups, given back
// with the line's button.

import SwiftUI
import ZephyrKit

struct RideAnnouncementToast: View {
    let announcement: RideAnnouncement
    var thumbBack: (() -> Void)?
    @Environment(\.floatsOverWorld) private var floats

    var body: some View {
        GlassToast(symbol: announcement.symbol, message: announcement.message, tone: tone, action: thumbAction, frosted: floats)
            .frame(maxWidth: 420)
            .accessibilityElement(children: .contain)
            .accessibilityAddTraits(.updatesFrequently)
    }

    private var thumbAction: GlassToast.Action? {
        guard announcement.canThumbBack, let thumbBack else { return nil }
        return GlassToast.Action(symbol: "hand.thumbsup", label: "Give a thumbs-up back", perform: thumbBack)
    }

    /// Climbs and sprints in their segment colours; the group's moves in the accent.
    private var tone: Banner.Tone? {
        switch announcement.kind {
        case .kom: .negative
        case .sprint: .positive
        case .attack, .breakaway, .caught, .levelUp, .badge, .joined, .left, .thumbsUp, .turnRound: nil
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

#Preview("Ride announcements, thumbs-up") {
    VStack(spacing: Theme.Spacing.md) {
        RideAnnouncementToast(announcement: .init(kind: .thumbsUp, message: "Lena Ostrow gives you a thumbs-up", rider: 4),
                              thumbBack: {})
        RideAnnouncementToast(announcement: .init(kind: .thumbsUp, message: "Thumbs-up to Lena Ostrow"))
        RideAnnouncementToast(announcement: .init(kind: .joined, message: "Kenji Morita joins Marit Dahl's group"))
        RideAnnouncementToast(announcement: .init(kind: .left, message: "Ines Duarte drops off Marit Dahl's group"))
        RideAnnouncementToast(announcement: .init(kind: .turnRound, message: "Turning round: the road ahead isn't on this device yet. Connect to ride on."))
    }
    .padding()
    .background(Theme.World.sky)
}
