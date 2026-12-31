// Components/LevelUpMoment.swift
// Zephyr
//
// A new level reached mid-ride, made a moment of: a frosted card over the road with the level large, a ring of the
// accent opening behind its badge, and what it unlocked in the Garage. It holds for eight seconds, then goes.

import SwiftUI
import ZephyrKit

struct LevelUpMoment: View {
    let level: Int
    var unlock: String?
    @State private var shown: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// `settled` starts it fully shown, for snapshots that render without appearing.
    init(level: Int, unlock: String? = nil, settled: Bool = false) {
        self.level = level
        self.unlock = unlock
        _shown = State(initialValue: settled)
    }

    var body: some View {
        VStack(spacing: Theme.Spacing.md) {
            badge
            VStack(spacing: Theme.Spacing.xs) {
                Text("LEVEL UP")
                    .font(.sectionLabel)
                    .tracking(2)
                    .foregroundStyle(Theme.accent)
                Text("Level \(level)")
                    .font(.metricHero)
                    .foregroundStyle(Theme.textPrimary)
                    .contentTransition(.numericText())
            }
            if let unlock {
                Label {
                    Text("\(unlock) unlocked in the Garage")
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "gift.fill").foregroundStyle(Theme.accent)
                }
                .font(.callout.weight(.medium))
                .foregroundStyle(Theme.textPrimary)
                .multilineTextAlignment(.center)
            }
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.lg)
        .frame(minWidth: 280, maxWidth: 420)
        .rideSurface(in: RoundedRectangle(cornerRadius: Theme.Radius.glass, style: .continuous))
        .scaleEffect(shown || reduceMotion ? 1 : 0.9)
        .opacity(shown ? 1 : 0)
        .onAppear { withAnimation(.spring(duration: 0.6, bounce: 0.3)) { shown = true } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(unlock.map { "Level up: level \(level). \($0) unlocked in the Garage." } ?? "Level up: level \(level).")
        .accessibilityAddTraits(.isStaticText)
    }

    private var badge: some View {
        ZStack {
            // The ring opens out once behind the badge and fades: the celebration, kept to one gesture.
            Circle()
                .stroke(Theme.accent, lineWidth: 3)
                .frame(width: 64, height: 64)
                .scaleEffect(shown && !reduceMotion ? 1.9 : 1)
                .opacity(shown ? 0 : 0.8)
                .animation(.easeOut(duration: 1.4).delay(0.2), value: shown)
            Circle()
                .fill(Theme.accentFill)
                .frame(width: 72, height: 72)
            Image(systemName: "arrow.up.circle.fill")
                .font(.system(size: 52, weight: .semibold))
                .foregroundStyle(Theme.accent)
                .symbolEffect(.bounce, options: .nonRepeating, value: shown)
        }
        .accessibilityHidden(true)
    }
}

#Preview("Level-up moment") {
    VStack(spacing: Theme.Spacing.lg) {
        LevelUpMoment(level: 18, unlock: "Violet mirror lenses")
        LevelUpMoment(level: 7)
    }
    .padding(40)
    .background(Theme.World.sky)
}
