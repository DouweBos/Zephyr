// Components/LevelCard.swift
// Zephyr
//
// The rider's level: a ring of progress to the next, the XP still to go, planned days kept in a row and the next
// Garage unlock.

import SwiftUI
import ZephyrKit

struct LevelCard: View {
    let progression: Progression
    /// Shows the chevron that says the card opens achievements.
    var opensAchievements = false

    private var level: Level { progression.level }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.lg) {
                LevelRing(level: level)
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                    Text("Level \(level.number)").font(.cardTitle).foregroundStyle(Theme.textPrimary)
                    Text(toNext).font(.monoCaption).foregroundStyle(Theme.textSecondary)
                    ProgressView(value: level.progress)
                        .tint(Theme.accent)
                        .accessibilityHidden(true)
                }
                if opensAchievements {
                    Image(systemName: "chevron.right").foregroundStyle(Theme.textSecondary).accessibilityHidden(true)
                }
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Theme.Spacing.lg) { facts }
                VStack(alignment: .leading, spacing: Theme.Spacing.xs) { facts }
            }
            .font(.caption)
            .foregroundStyle(Theme.textSecondary)
        }
        .card()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Level \(level.number)")
        .accessibilityValue("\(toNext). \(streakText). \(nextUnlock ?? "")")
        .accessibilityHint(opensAchievements ? "Opens achievements and badges" : "")
    }

    @ViewBuilder private var facts: some View {
        Label(streakText, systemImage: "calendar.badge.checkmark")
        Label("\(progression.earnedAchievements) achievements, \(progression.earnedBadges) route badges", systemImage: "rosette")
        if let nextUnlock { Label(nextUnlock, systemImage: "lock.open") }
    }

    private var toNext: String {
        guard let remaining = level.xpToNext else { return "\(level.xp.formatted()) XP, the top level" }
        return "\(level.xp.formatted()) XP, \(remaining.formatted()) to level \(level.number + 1)"
    }

    private var streakText: String {
        progression.streak == 1 ? "1 day on plan" : "\(progression.streak) days on plan"
    }

    private var nextUnlock: String? {
        GarageUnlocks.next(after: level.number).map { "\($0.item.title) at level \($0.level)" }
    }
}

/// The level number inside a ring filled to the next level.
struct LevelRing: View {
    let level: Level
    var size: CGFloat = 56

    var body: some View {
        ZStack {
            Circle().stroke(Theme.subtleFill, lineWidth: 5)
            Circle()
                .trim(from: 0, to: level.progress)
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                .rotationEffect(.degrees(-90))
            Text("\(level.number)").font(.metric).foregroundStyle(Theme.textPrimary).minimumScaleFactor(0.5)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

#Preview("Level card") {
    VStack {
        LevelCard(progression: AppSession.preview().training.progression, opensAchievements: true)
        LevelCard(progression: .empty)
    }
    .padding()
    .frame(width: 520)
    .background(Theme.background)
}
