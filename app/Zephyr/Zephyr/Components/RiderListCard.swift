// Components/RiderListCard.swift
// Zephyr
//
// The riders round you in a ride, front to back: name, W/kg and the gap to you in seconds, your own row lit, and a
// slipstream badge with the drag it saves while you're on a wheel.

import SwiftUI
import ZephyrKit

struct RiderListCard: View {
    let standings: [GroupStanding]
    /// Your share of air drag saved; the badge shows from `shownDraft`.
    let draft: Double
    /// Glass over the ride's world; a plain card in the phone remote's scrolling list.
    var floating = true

    static let shownDraft = 0.05

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack {
                Text("GROUP").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                Spacer(minLength: Theme.Spacing.sm)
                if draft >= Self.shownDraft { DraftBadge(draft: draft) }
            }
            ForEach(standings) { rider in
                row(rider)
            }
        }
        .modifier(Surface(floating: floating))
    }

    private struct Surface: ViewModifier {
        let floating: Bool

        func body(content: Content) -> some View {
            if floating {
                content
                    .padding(Theme.Spacing.md)
                    .frame(width: 236, alignment: .leading)
                    .glass(in: RoundedRectangle(cornerRadius: Theme.Radius.glass))
            } else {
                content.frame(maxWidth: .infinity, alignment: .leading).card()
            }
        }
    }

    private func row(_ rider: GroupStanding) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
            Text(rider.name)
                .font(rider.isYou ? .rowTitle.weight(.semibold) : .rowTitle)
                .foregroundStyle(Theme.textPrimary)
                .lineLimit(1)
            Spacer(minLength: Theme.Spacing.xs)
            Text(String(format: "%.1f", rider.wattsPerKg))
                .font(.monoCaption)
                .foregroundStyle(Theme.textSecondary)
            Text(rider.isYou ? "" : Self.gap(rider.gapSeconds))
                .font(.monoCaption)
                .foregroundStyle(Theme.textPrimary)
                .frame(width: 44, alignment: .trailing)
        }
        .padding(.horizontal, Theme.Spacing.sm)
        .padding(.vertical, 3)
        .background(rider.isYou ? Theme.selectionFill : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.tile))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.accessibilityLabel(rider))
    }

    /// "+4s" ahead of you, "−12s" behind, "0s" level, minutes past a minute.
    static func gap(_ seconds: Double) -> String {
        let whole = Int(abs(seconds).rounded())
        guard whole > 0 else { return "0s" }
        let sign = seconds >= 0 ? "+" : "−"
        return whole < 60 ? "\(sign)\(whole)s" : "\(sign)\(whole / 60):\(String(format: "%02d", whole % 60))"
    }

    static func accessibilityLabel(_ rider: GroupStanding) -> String {
        let effort = String(format: "%.1f watts per kilo", rider.wattsPerKg)
        guard !rider.isYou else { return "You, \(effort)" }
        let seconds = Int(abs(rider.gapSeconds).rounded())
        return "\(rider.name), \(effort), \(seconds) seconds \(rider.gapSeconds >= 0 ? "ahead" : "behind")"
    }
}

/// You're on a wheel: the slipstream and the share of drag it saves.
struct DraftBadge: View {
    let draft: Double

    var body: some View {
        Label("\(Int((draft * 100).rounded()))%", systemImage: "wind")
            .font(.monoCaption)
            .foregroundStyle(Theme.accent)
            .accessibilityLabel("Drafting, saving \(Int((draft * 100).rounded())) percent of the drag")
    }
}

extension GroupStanding {
    static let preview: [GroupStanding] = [
        .init(id: 4, name: "Lena Ostrow", wattsPerKg: 3.4, gapSeconds: 2.6, isYou: false),
        .init(id: 1, name: "Joost Verhagen", wattsPerKg: 2.9, gapSeconds: 1.2, isYou: false),
        .init(id: 3, name: "Ines Duarte", wattsPerKg: 2.7, gapSeconds: 0.3, isYou: false),
        .init(id: 0, name: "You", wattsPerKg: 2.8, gapSeconds: 0, isYou: true),
        .init(id: 2, name: "Kenji Morita", wattsPerKg: 2.5, gapSeconds: -0.4, isYou: false),
        .init(id: 5, name: "Freya Holm", wattsPerKg: 2.6, gapSeconds: -1.1, isYou: false),
        .init(id: 6, name: "Oskar Brandt", wattsPerKg: 1.9, gapSeconds: -14.8, isYou: false),
        .init(id: 7, name: "Hana Novak", wattsPerKg: 2.2, gapSeconds: -73, isYou: false)
    ]
}

#Preview("Rider list, drafting") {
    RiderListCard(standings: GroupStanding.preview, draft: 0.34)
        .padding()
        .background(Theme.World.sky)
}

#Preview("Rider list, in the wind") {
    RiderListCard(standings: GroupStanding.preview.filter { $0.gapSeconds <= 0 }, draft: 0.01)
        .padding()
        .background(Theme.World.sky)
}
