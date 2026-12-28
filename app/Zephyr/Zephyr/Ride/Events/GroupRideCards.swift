// Ride/Events/GroupRideCards.swift
// Zephyr
//
// A group ride's etiquette in the HUD: the fence's countdown off the front, and leaving the event when it runs out.

import SwiftUI
import ZephyrKit

/// Past the fence ahead of the group ride's leader: ease off, then the last seconds before you leave the event.
struct FenceCard: View {
    let status: FenceStatus

    var body: some View {
        VStack(spacing: Theme.Spacing.xs) {
            Label(Self.title(status), systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(Theme.warning)
                .monospacedDigit()
            Text("\(Int(status.pastFenceM.rounded())) m past the fence").font(.monoCaption).foregroundStyle(Theme.textSecondary)
        }
        .padding(Theme.Spacing.md)
        .rideSurface()
        .accessibilityElement(children: .combine)
    }

    /// "Ahead of the group by 6 s · ease off", then "Ease off or you leave the event · 8".
    static func title(_ status: FenceStatus) -> String {
        status.isLastSeconds ? "Ease off or you leave the event · \(status.secondsLeft)"
            : "Ahead of the group by \(Int(status.aheadSeconds.rounded())) s · ease off"
    }
}

/// The countdown ran out: you're out of the event and riding on free.
struct LeftEventCard: View {
    var body: some View {
        Label("You left the event · riding on as a free ride", systemImage: "arrow.uturn.right")
            .font(.headline)
            .foregroundStyle(Theme.textPrimary)
            .padding(Theme.Spacing.md)
            .rideSurface()
    }
}

#Preview("Group ride fence") {
    VStack(spacing: Theme.Spacing.md) {
        FenceCard(status: FenceStatus(aheadSeconds: 6.4, pastFenceM: 12, secondsLeft: 24))
        FenceCard(status: FenceStatus(aheadSeconds: 11, pastFenceM: 48, secondsLeft: 8))
        LeftEventCard()
    }
    .padding()
    .environment(\.floatsOverWorld, false)
}
