// Ride/Summary/RideProgressReveal.swift
// Zephyr
//
// The ride's progress on the Mac's summary, animated in as the server answers the upload: the XP counting up, the
// level bar filling from where it stood, then each unlock and badge popping in. A placeholder holds its place meanwhile.

import SwiftUI
import ZephyrKit

struct RideProgressReveal: View {
    let moment: ProgressMoment?
    let upload: RideUploadState

    var body: some View {
        if let moment {
            RideProgressAnimated(moment: moment)
        } else if upload == .unsaved {
            placeholder(spinning: false, "Not scored yet", "XP, level and badges come once the ride is saved.")
        } else if upload == .sending {
            placeholder(spinning: true, "Scoring your ride", "XP, level and badges come from Zephyr's server.")
        } else if upload == .waiting {
            placeholder(spinning: false, "Not scored yet", "XP, level and badges come when Zephyr's server has the ride.")
        }
    }

    private func placeholder(spinning: Bool, _ title: String, _ detail: String) -> some View {
        HStack(spacing: Theme.Spacing.md) {
            ZStack {
                Circle().stroke(Theme.subtleFill, lineWidth: 5)
                if spinning { ProgressView().controlSize(.small) } else { Image(systemName: "icloud.slash").foregroundStyle(Theme.textSecondary) }
            }
            .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.cardTitle).foregroundStyle(Theme.textPrimary)
                Text(detail).font(.caption).foregroundStyle(Theme.textSecondary)
                Capsule().fill(Theme.subtleFill).frame(height: 6)
            }
        }
        .padding(Theme.Spacing.md)
        .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .combine)
    }
}

/// Counts up and fills once on appear; at once with Reduce Motion.
private struct RideProgressAnimated: View {
    let moment: ProgressMoment
    @State private var shownXP = 0
    @State private var bar: Double = 0
    @State private var revealed = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var items: [(item: EarnedItem, kind: String)] {
        moment.unlocks.map { ($0, "Unlocked") } + moment.routeBadges.map { ($0, "Route badge") }
            + moment.achievements.map { ($0, "Achievement") } + (moment.stages ?? []).map { ($0, "Frame upgraded") }
    }

    /// Where the bar stood before the ride: empty after a level-up.
    private var startFraction: Double {
        guard !moment.leveledUp, let next = moment.level.nextXP, next > moment.level.startXP else { return 0 }
        return max(0, Double(moment.level.xp - moment.xp - moment.level.startXP) / Double(next - moment.level.startXP))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.md) {
                LevelRing(level: moment.level, size: 52)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.sm) {
                        Text("+\(shownXP.formatted()) XP")
                            .font(.metric)
                            .foregroundStyle(Theme.textPrimary)
                            .contentTransition(.numericText(value: Double(shownXP)))
                        if moment.bonus != .none {
                            Text("\(moment.bonus.title), +\(moment.bonusXP.formatted())").font(.monoCaption).foregroundStyle(Theme.success)
                        }
                        if let drops = moment.drops, drops > 0 {
                            Label("+\(drops.formatted()) drops", systemImage: "drop.fill").font(.monoCaption).foregroundStyle(Theme.accent)
                        }
                        Spacer()
                        if moment.leveledUp {
                            Label("Level \(moment.level.number)", systemImage: "arrow.up.circle.fill")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Theme.accent)
                                .opacity(bar >= moment.level.progress ? 1 : 0)
                        }
                    }
                    Capsule().fill(Theme.subtleFill).frame(height: 8)
                        .overlay(alignment: .leading) {
                            GeometryReader { proxy in Capsule().fill(Theme.accent).frame(width: proxy.size.width * bar) }
                        }
                        .accessibilityHidden(true)
                    Text(levelLine).font(.monoCaption).foregroundStyle(Theme.textSecondary)
                }
            }
            if !items.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 180), spacing: Theme.Spacing.sm)], alignment: .leading,
                          spacing: Theme.Spacing.sm) {
                    ForEach(Array(items.enumerated()), id: \.offset) { index, entry in
                        tile(entry.item, kind: entry.kind)
                            .opacity(index < revealed ? 1 : 0)
                            .scaleEffect(index < revealed ? 1 : 0.6)
                    }
                }
            }
        }
        .padding(Theme.Spacing.md)
        .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("+\(moment.xp) XP\(moment.drops.map { ", +\($0) drops" } ?? ""). \(levelLine)")
        .accessibilityValue(items.map { "\($0.kind): \($0.item.title)" }.joined(separator: ", "))
        .task { await play() }
    }

    private var levelLine: String {
        guard let remaining = moment.level.xpToNext else { return "Level \(moment.level.number), the top level" }
        return "Level \(moment.level.number), \(remaining.formatted()) XP to level \(moment.level.number + 1)"
    }

    private func tile(_ item: EarnedItem, kind: String) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: item.symbol)
                .font(.title3)
                .foregroundStyle(Theme.onAccent)
                .frame(width: 36, height: 36)
                .background(Theme.accent, in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(kind.uppercased()).font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                Text(item.title).font(.rowTitle).foregroundStyle(Theme.textPrimary).lineLimit(2)
            }
            Spacer(minLength: 0)
        }
        .padding(Theme.Spacing.sm)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
    }

    private func play() async {
        guard !reduceMotion else {
            shownXP = moment.xp
            bar = moment.level.progress
            revealed = items.count
            return
        }
        bar = startFraction
        try? await Task.sleep(for: .milliseconds(250))
        withAnimation(.easeOut(duration: 1.0)) {
            shownXP = moment.xp
            bar = moment.level.progress
        }
        try? await Task.sleep(for: .milliseconds(1_000))
        for index in items.indices {
            withAnimation(.spring(duration: 0.4, bounce: 0.4)) { revealed = index + 1 }
            try? await Task.sleep(for: .milliseconds(250))
        }
    }
}

#Preview("Ride progress reveal") {
    VStack(spacing: Theme.Spacing.lg) {
        RideProgressReveal(moment: .preview, upload: .saved)
        RideProgressReveal(moment: nil, upload: .sending)
        RideProgressReveal(moment: nil, upload: .waiting)
    }
    .padding()
    .frame(width: 760)
    .glass(in: RoundedRectangle(cornerRadius: Theme.Radius.glass))
    .padding()
    .background(Theme.World.sky)
}
