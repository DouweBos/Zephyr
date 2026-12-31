// Components/ProgressMomentView.swift
// Zephyr
//
// A ride's progress on its summary, calmly: the XP it earned and why, the level bar, and a line for a level-up, what
// it unlocked and any badge. The phone shows the same as a toast.

import SwiftUI
import ZephyrKit

struct ProgressMomentView: View {
    let moment: ProgressMoment

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(spacing: Theme.Spacing.md) {
                LevelRing(level: moment.level, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.sm) {
                        Text("+\(moment.xp.formatted()) XP").font(.metricSmall).foregroundStyle(Theme.textPrimary)
                        if moment.bonus != .none {
                            Text("\(moment.bonus.title), +\(moment.bonusXP.formatted())").font(.monoCaption).foregroundStyle(Theme.success)
                        }
                        if let drops = moment.drops, drops > 0 {
                            Label("+\(drops.formatted()) drops", systemImage: "drop.fill").font(.monoCaption).foregroundStyle(Theme.accent)
                        }
                    }
                    ProgressView(value: moment.level.progress).tint(Theme.accent).accessibilityHidden(true)
                    Text(levelLine).font(.monoCaption).foregroundStyle(Theme.textSecondary)
                }
            }
            if moment.leveledUp {
                Label("Level \(moment.level.number)", systemImage: "arrow.up.circle.fill").font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.accent)
            }
            ForEach(moment.unlocks + moment.routeBadges + moment.achievements + (moment.stages ?? []), id: \.self) { item in
                Label(item.title, systemImage: item.symbol).font(.subheadline).foregroundStyle(Theme.textPrimary)
                    .accessibilityLabel(label(for: item))
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var levelLine: String {
        guard let remaining = moment.level.xpToNext else { return "Level \(moment.level.number), the top level" }
        return "Level \(moment.level.number), \(remaining.formatted()) XP to level \(moment.level.number + 1)"
    }

    private func label(for item: EarnedItem) -> String {
        if moment.unlocks.contains(item) { return "Unlocked in the Garage: \(item.title)" }
        if moment.routeBadges.contains(item) { return "Route badge: \(item.title)" }
        if moment.stages?.contains(item) == true { return "Frame upgraded: \(item.title)" }
        return "Achievement: \(item.title)"
    }
}

extension ProgressMoment {
    /// One line for a toast: the level-up first, then the first badge, with how many more.
    var headline: String {
        var parts: [String] = []
        if leveledUp {
            parts.append(unlocks.first.map { "Level \(level.number): \($0.title) unlocked" } ?? "Level \(level.number)")
        }
        let badges = routeBadges + achievements
        if let first = badges.first {
            parts.append(badges.count > 1 ? "\(first.title) and \(badges.count - 1) more" : first.title)
        }
        return parts.isEmpty ? "+\(xp.formatted()) XP" : parts.joined(separator: " · ")
    }

    var symbol: String { leveledUp ? "arrow.up.circle.fill" : (routeBadges + achievements).first?.symbol ?? "plus.circle.fill" }

    static let preview = ProgressMoment(
        xp: 1_140, bonus: .nailed, bonusXP: 570, level: Level(number: 11, xp: 33_000, startXP: 32_500, nextXP: 38_500), previousLevel: 10,
        unlocks: [EarnedItem(title: "Gold mirror lenses", symbol: "eyeglasses")],
        routeBadges: [EarnedItem(title: "Polder Ring", symbol: "checkmark.seal.fill")],
        achievements: [EarnedItem(title: "VO2max, nailed", symbol: "lungs.fill")], drops: 1_240,
        stages: [EarnedItem(title: "Gale: stage 3/5", symbol: "wrench.and.screwdriver.fill")])
}

#Preview("Progress moment") {
    VStack(spacing: Theme.Spacing.lg) {
        ProgressMomentView(moment: .preview)
        ProgressMomentView(moment: ProgressMoment(xp: 600, bonus: .none, bonusXP: 0,
                                                  level: Level(number: 10, xp: 30_000, startXP: 27_000, nextXP: 32_500),
                                                  previousLevel: 10, unlocks: [], routeBadges: [], achievements: []))
        GlassToast(symbol: ProgressMoment.preview.symbol, message: ProgressMoment.preview.headline)
    }
    .padding()
    .frame(width: 520)
    .glass(in: RoundedRectangle(cornerRadius: Theme.Radius.glass))
    .padding()
    .background(Theme.World.sky)
}
