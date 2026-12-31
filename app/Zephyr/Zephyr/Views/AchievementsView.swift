// Views/AchievementsView.swift
// Zephyr
//
// Achievements and badges, under Progress: the level, how XP is earned, the Garage's unlocks, achievements by group
// and a badge for every route.

import SwiftUI
import ZephyrKit

struct AchievementsView: View {
    @Environment(AppSession.self) private var app

    private var progression: Progression { app.training.progression }
    private var columns: [GridItem] { [GridItem(.adaptive(minimum: 260), spacing: Theme.Spacing.sm, alignment: .top)] }
    private var badgeColumns: [GridItem] { [GridItem(.adaptive(minimum: 96), spacing: Theme.Spacing.sm, alignment: .top)] }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                LevelCard(progression: progression)
                XPRulesCard(ride: progression.ride)
                garageRow
                ForEach(Achievement.Group.allCases) { group in
                    SectionHeader(title: group.title, detail: earned(in: group))
                    LazyVGrid(columns: columns, spacing: Theme.Spacing.sm) {
                        ForEach(progression.achievements.filter { $0.group == group }) { AchievementTile(achievement: $0) }
                    }
                }
                badges("Route badges", progression.routeBadges.filter { !$0.isClassicClimb })
                badges("Classic climbs", progression.routeBadges.filter(\.isClassicClimb))
            }
            .padding(Theme.Spacing.lg)
            .frame(maxWidth: 820)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .navigationTitle("Achievements")
    }

    private func earned(in group: Achievement.Group) -> String {
        let all = progression.achievements.filter { $0.group == group }
        return "\(all.filter(\.isEarned).count) of \(all.count)"
    }

    private func badges(_ title: String, _ badges: [RouteBadge]) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            SectionHeader(title: title, detail: "\(badges.filter(\.isEarned).count) of \(badges.count)")
            LazyVGrid(columns: badgeColumns, spacing: Theme.Spacing.sm) {
                ForEach(badges) { RouteBadgeTile(badge: $0) }
            }
            .card(padding: Theme.Spacing.md)
            Text("Ride a whole lap of a route in Zephyr Ride to earn its badge.").font(.caption).foregroundStyle(Theme.textSecondary)
        }
    }

    private var garageRow: some View {
        let count = progression.garage
        return NavigationLink { GarageView() } label: {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: "bicycle").font(.title2).foregroundStyle(Theme.accent).frame(width: 36).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Garage unlocks").font(.headline).foregroundStyle(Theme.textPrimary)
                    Text("\(count.unlocked) of \(count.total) kits, paints, lenses and wheels unlocked. Looks only.")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(Theme.textSecondary).accessibilityHidden(true)
            }
            .card()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Garage unlocks: \(count.unlocked) of \(count.total)")
    }
}

/// How XP is earned, in three lines: time, the plan, and that nothing costs XP.
struct XPRulesCard: View {
    /// The server's snapshot, for its XP a minute and daily cap.
    let ride: RideProgressSnapshot

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("How XP works").font(.cardTitle).foregroundStyle(Theme.textPrimary)
            Label("\(ride.xpPerMinute) XP a minute of riding or strength, up to \(ride.dailyMinutesCap / 60) hours a day.",
                  systemImage: "clock")
            Label("Half as much again for a planned session done as planned; double when its intervals are on target.",
                  systemImage: "checkmark.circle")
            Label("Riding harder than planned earns the time only. Rest days keep your streak; nothing ever costs XP.",
                  systemImage: "leaf")
        }
        .font(.subheadline)
        .foregroundStyle(Theme.textSecondary)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityElement(children: .combine)
    }
}

#Preview("Achievements") {
    NavigationStack { AchievementsView() }
        .environment(AppSession.preview())
        .frame(width: 820, height: 900)
}
