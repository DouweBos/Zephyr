// Ride/Events/GroupRideCards.swift
// Zephyr
//
// A group ride's etiquette in the HUD: the fence's countdown off the front, leaving the event when it runs out, and the
// sticky bottle back to the group when you're dropped.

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

/// Off the back of a group ride: how far the group is, and the sticky bottle (ready, cooling down, or towing you).
struct CatchUpCard: View {
    let status: CatchUpStatus
    /// Nil where the bottle can't be taken from (a read-only view).
    var take: (() -> Void)?
    var width: CGFloat? = 280

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Label(status.isTowing ? "On the bottle · \(Int(status.metresToGroup.rounded())) m to go"
                                  : "Too far behind · \(Int(status.metresToGroup.rounded())) m to the group",
                  systemImage: status.isTowing ? "arrow.right.to.line" : "exclamationmark.triangle.fill")
                .font(.caption.weight(.semibold))
                .foregroundStyle(status.isTowing ? Theme.accent : Theme.warning)
                .monospacedDigit()
            if let take, !status.isTowing {
                Button(action: take) {
                    Label(status.isReady ? "Sticky bottle" : "Again in \(Format.clock(status.readyInSeconds))", systemImage: "waterbottle.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .disabled(!status.isReady)
                .accessibilityLabel(status.isReady ? "Sticky bottle: a tow back to the group"
                                                   : "Sticky bottle, again in \(status.readyInSeconds) seconds")
            }
            Text("A tow back to the group's tail; your power and the plan's load don't change.")
                .font(.caption2)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(Theme.Spacing.md)
        .frame(width: width)
        .frame(maxWidth: width ?? .infinity, alignment: .leading)
        .rideSurface()
    }
}

#Preview("Group ride catch-up") {
    VStack(spacing: Theme.Spacing.md) {
        CatchUpCard(status: CatchUpStatus(metresToGroup: 85, readyInSeconds: 0, isTowing: false)) {}
        CatchUpCard(status: CatchUpStatus(metresToGroup: 34, readyInSeconds: 165, isTowing: true)) {}
        CatchUpCard(status: CatchUpStatus(metresToGroup: 60, readyInSeconds: 95, isTowing: false)) {}
    }
    .padding()
    .environment(\.floatsOverWorld, false)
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
