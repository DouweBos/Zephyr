// Components/AchievementViews.swift
// Zephyr
//
// Achievements and route badges: a tile per achievement with its progress, a seal per route, and the small seal a
// route card wears once its badge is earned.

import SwiftUI
import ZephyrKit

/// One achievement: earned ones in the accent with when and how often, the rest muted with how far along.
struct AchievementTile: View {
    let achievement: Achievement

    var body: some View {
        HStack(alignment: .top, spacing: Theme.Spacing.md) {
            Image(systemName: achievement.symbol)
                .font(.title3)
                .foregroundStyle(achievement.isEarned ? Theme.accent : Theme.textSecondary)
                .frame(width: 40, height: 40)
                .background(achievement.isEarned ? Theme.accentFill : Theme.subtleFill, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline) {
                    Text(achievement.title).font(.rowTitle).foregroundStyle(Theme.textPrimary)
                    if achievement.count > 1 {
                        Text("×\(achievement.count)").font(.monoCaption).foregroundStyle(Theme.accent)
                    }
                }
                Text(achievement.detail).font(.caption).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
                if let date = achievement.earned.last {
                    Text(achievement.count > 1 ? "Last \(date.formatted(date: .abbreviated, time: .omitted))"
                        : date.formatted(date: .abbreviated, time: .omitted))
                        .font(.monoCaption)
                        .foregroundStyle(Theme.success)
                } else if let progress = achievement.progress {
                    ProgressView(value: min(1, max(0, progress))).tint(Theme.accent)
                    if let label = achievement.progressLabel {
                        Text(label).font(.monoCaption).foregroundStyle(Theme.textSecondary)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: Theme.Spacing.md)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(achievement.title)
        .accessibilityValue(accessibilityValue)
    }

    private var accessibilityValue: String {
        if let date = achievement.earned.last {
            let times = achievement.count > 1 ? "Earned \(achievement.count) times, last" : "Earned"
            return "\(times) \(date.formatted(date: .long, time: .omitted)). \(achievement.detail)"
        }
        return "Not yet earned. \(achievement.detail) \(achievement.progressLabel ?? "")"
    }
}

/// A route's badge: a seal, filled once ridden end to end, with how many times.
struct RouteBadgeTile: View {
    let badge: RouteBadge

    var body: some View {
        VStack(spacing: Theme.Spacing.xs) {
            Image(systemName: badge.isEarned ? (badge.isClassicClimb ? "flag.circle.fill" : "checkmark.seal.fill") : "seal")
                .font(.title)
                .foregroundStyle(badge.isEarned ? Theme.accent : Theme.textSecondary.opacity(0.5))
                .accessibilityHidden(true)
            Text(badge.completions.count > 1 ? "\(badge.name) ×\(badge.completions.count)" : badge.name)
                .font(.caption.weight(.medium))
                .foregroundStyle(badge.isEarned ? Theme.textPrimary : Theme.textSecondary)
                .multilineTextAlignment(.center)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .padding(.vertical, Theme.Spacing.xs)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(badge.name) route badge")
        .accessibilityValue(badge.isEarned ? "Earned, ridden \(badge.completions.count) times" : "Not yet earned")
    }
}

/// The seal a route wears on its card and page once its badge is earned.
struct RouteBadgeSeal: View {
    let badge: RouteBadge?

    var body: some View {
        if let badge, badge.isEarned {
            Label(badge.completions.count > 1 ? "Ridden ×\(badge.completions.count)" : "Badge earned", systemImage: "checkmark.seal.fill")
                .font(.monoCaption)
                .foregroundStyle(Theme.accent)
                .accessibilityLabel("Route badge earned")
        }
    }
}

/// A route page's line about its badge: earned and how often, or how to earn it.
struct RouteBadgeLine: View {
    let badge: RouteBadge

    var body: some View {
        if badge.isEarned {
            let times = badge.completions.count
            Label(times > 1 ? "Route badge earned, ridden end to end \(times) times" : "Route badge earned", systemImage: "checkmark.seal.fill")
                .font(.subheadline)
                .foregroundStyle(Theme.accent)
        } else {
            Label("Ride a whole lap to earn this route's badge.", systemImage: "seal")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
        }
    }
}

#Preview("Achievement tiles") {
    let progression = AppSession.preview().training.progression
    ScrollView {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 260))], spacing: Theme.Spacing.sm) {
            ForEach(progression.achievements) { AchievementTile(achievement: $0) }
        }
        .padding()
    }
    .frame(width: 600, height: 700)
    .background(Theme.background)
}

#Preview("Route badges") {
    let badges = [RouteBadge(id: "polder-ring", name: "Polder Ring", isClassicClimb: false, completions: [.now, .now]),
                  RouteBadge(id: "harbour-crit", name: "Harbour Crit", isClassicClimb: false, completions: []),
                  RouteBadge(id: "alpe-dhuez", name: "Alpe d'Huez", isClassicClimb: true, completions: [.now])]
    VStack {
        HStack { ForEach(badges) { RouteBadgeTile(badge: $0) } }
        RouteBadgeSeal(badge: badges[0])
        RouteBadgeLine(badge: badges[0])
        RouteBadgeLine(badge: badges[1])
    }
    .padding()
    .frame(width: 420)
    .background(Theme.background)
}
