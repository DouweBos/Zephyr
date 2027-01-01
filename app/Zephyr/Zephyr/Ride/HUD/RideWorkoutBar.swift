// Ride/HUD/RideWorkoutBar.swift
// Zephyr
//
// The workout over the world, as JOIN lays it out: the interval's target big in its zone's colour, the countdown to the
// next block, and the blocks coming as zone-coloured bars. Compliance is a colour and an arrow, not a percentage.

import SwiftUI
import ZephyrKit

/// The blocks the bar shows: the current one and those starting within the next 20 minutes, at least three.
enum WorkoutBarBlocks {
    static let horizonSec = 20 * 60
    static let minimum = 3

    static func window(_ intervals: [ResolvedInterval], position: Int) -> [ResolvedInterval] {
        guard let current = intervals.firstIndex(where: { position < $0.endSec }) else { return [] }
        let coming = intervals[current...]
        let soon = coming.prefix { $0.startSec < position + horizonSec }
        return Array(soon.count >= minimum ? soon : coming.prefix(minimum))
    }
}

/// How the interval's average sits against its target: green inside the band, amber with a way to go outside it.
enum WorkoutBarCompliance: Equatable {
    case onTarget, under, over

    init?(average: Double?, asked: Double?) {
        guard let average, let asked, asked > 0 else { return nil }
        let ratio = average / asked
        self = WorkoutCompliance.band.contains(ratio) ? .onTarget : ratio < WorkoutCompliance.band.lowerBound ? .under : .over
    }

    var color: Color { self == .onTarget ? Theme.success : Theme.warning }
    var symbol: String {
        switch self {
        case .onTarget: "checkmark"
        case .under: "arrow.up"
        case .over: "arrow.down"
        }
    }

    var spoken: String {
        switch self {
        case .onTarget: "on target"
        case .under: "push a little harder"
        case .over: "ease off a little"
        }
    }
}

struct RideWorkoutBar: View {
    let player: WorkoutPlayer
    let ftp: Double
    let intervalAverage: Double?
    var style = Style.wide

    enum Style {
        /// Over the Mac's world: one wide bar under the strip.
        case wide
        /// In a device's panel: its width, without the countdown the panel's numbers already show.
        case panel
        /// A column at the side of a stand's world, so the road stays clear.
        case column
    }

    static let columnWidth: CGFloat = 340
    private var compact: Bool { style == .panel }

    static let width: CGFloat = 660
    private var compliance: WorkoutBarCompliance? {
        guard player.current?.freeRide != true, player.targetWatts != nil else { return nil }
        return WorkoutBarCompliance(average: intervalAverage, asked: player.askedWatts)
    }

    var body: some View {
        if style == .column { column } else { bar }
    }

    private var column: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            current
            countdown
            blocks.frame(height: 32)
            HStack {
                Text("WORKOUT LEFT").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                Spacer()
                Text(Format.clock(player.timeLeft)).font(.metric).foregroundStyle(Theme.textPrimary)
            }
            .accessibilityElement(children: .combine)
            notes
        }
        .padding(Theme.Spacing.md)
        .frame(width: Self.columnWidth, alignment: .leading)
        .hudPanel(in: RoundedRectangle(cornerRadius: Theme.Radius.glass, style: .continuous))
    }

    private var blocks: some View {
        WorkoutBlocksView(blocks: WorkoutBarBlocks.window(player.intervals, position: player.position), position: player.position,
                          ftp: ftp, fill: compliance?.color ?? Theme.textPrimary)
    }

    @ViewBuilder private var notes: some View {
        if let cue = player.cue {
            Label(cue, systemImage: "text.bubble").font(.callout.weight(.medium)).foregroundStyle(Theme.textPrimary)
        }
        if let note = RideWorkoutCard.note(player.ergStatus) { Text(note).font(.caption).foregroundStyle(Theme.warning) }
    }

    private var bar: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(alignment: .center, spacing: Theme.Spacing.lg) {
                current
                Spacer(minLength: Theme.Spacing.md)
                if !compact {
                    countdown
                    Spacer(minLength: Theme.Spacing.md)
                }
                VStack(alignment: .trailing, spacing: 2) {
                    Text("WORKOUT LEFT").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                    Text(Format.clock(player.timeLeft)).font(.metric).foregroundStyle(Theme.textPrimary)
                }
                .accessibilityElement(children: .combine)
            }
            blocks.frame(height: 44)
            notes
        }
        .padding(Theme.Spacing.md)
        .frame(width: compact ? nil : Self.width)
        .frame(maxWidth: compact ? .infinity : nil)
        .hudPanel(in: RoundedRectangle(cornerRadius: Theme.Radius.glass, style: .continuous))
    }

    private var current: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: Theme.Spacing.xs) {
                Text(player.current?.label ?? "Done").font(.rowTitle).foregroundStyle(Theme.textPrimary)
                if let index = player.currentIndex {
                    Text("\(index + 1) of \(player.intervals.count)").font(.monoCaption).foregroundStyle(Theme.textSecondary)
                }
                if player.ergStatus == .holding {
                    Text("ERG")
                        .font(.sectionLabel)
                        .foregroundStyle(Theme.onAccent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Theme.accent, in: Capsule())
                        .accessibilityLabel("ERG holds the target")
                }
            }
            HStack(spacing: Theme.Spacing.sm) {
                // The zone as a swatch beside dark numerals: zone 1's grey and zone 3's yellow vanish on the frost as text.
                Capsule()
                    .fill(player.current?.freeRide == true ? Theme.textSecondary.opacity(0.4) : Theme.zone((player.askedWatts ?? 0) / ftp))
                    .frame(width: 6, height: 30)
                Text(target)
                    .font(.metricLarge)
                    .foregroundStyle(Theme.textPrimary)
                if let compliance {
                    Image(systemName: compliance.symbol)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(Theme.onAccent)
                        .frame(width: 28, height: 28)
                        .background(compliance.color, in: Circle())
                }
            }
            .padding(.horizontal, Theme.Spacing.sm)
            .padding(.vertical, 2)
            .overlay(Capsule().stroke(compliance?.color ?? .clear, lineWidth: 2.5))
            .animation(.easeInOut(duration: 0.4), value: compliance)
            if let cadence = player.current?.cadence {
                Text("\(cadence) rpm").font(.monoCaption).foregroundStyle(Theme.textSecondary)
            } else if let guide = player.guideWatts {
                Text("About \(guide) W as a guide").font(.monoCaption).foregroundStyle(Theme.textSecondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(player.current?.label ?? "Done"), target \(target)")
        .accessibilityValue(compliance?.spoken ?? "")
    }

    private var countdown: some View {
        VStack(spacing: 0) {
            Text(Format.clock(player.timeLeftInInterval))
                .font(style == .column ? .metricStandCountdown : .metricHero)
                .foregroundStyle(Theme.textPrimary)
                .contentTransition(.numericText(countsDown: true))
            if let next = player.next {
                HStack(spacing: 4) {
                    Text("then \(next.label) ·").foregroundStyle(Theme.textSecondary)
                    Text(RideWorkoutCard.nextTarget(next, watts: player.nextTargetWatts)).foregroundStyle(Theme.zone(next.target(at: 0) / ftp))
                }
                .font(.monoCaption)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var target: String {
        if let watts = player.targetWatts { return "\(watts) W" }
        if player.current?.freeRide == true { return "Free ride" }
        return player.guideWatts != nil ? "By feel" : "All out"
    }
}

/// The coming blocks side by side, each as wide as it lasts and as tall as it's hard; the current one fills as it runs,
/// outlined in `fill`.
struct WorkoutBlocksView: View {
    let blocks: [ResolvedInterval]
    let position: Int
    let ftp: Double
    let fill: Color

    var body: some View {
        GeometryReader { proxy in
            let total = Double(max(1, blocks.reduce(0) { $0 + $1.durationSec }))
            let ceiling = max(1.2, (blocks.map { $0.highWatts / max(1, ftp) }.max() ?? 1) * 1.05)
            let gaps = CGFloat(max(0, blocks.count - 1)) * 3
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(blocks) { block in
                    let colour = block.freeRide ? Theme.textSecondary.opacity(0.4) : Theme.zone(block.target(at: 0) / max(1, ftp))
                    let height = max(6, proxy.size.height * (block.target(at: 0) / max(1, ftp)) / ceiling)
                    let isCurrent = position >= block.startSec && position < block.endSec
                    ZStack(alignment: .leading) {
                        // The current block runs from faint to full in its zone's colour, outlined in how it's going.
                        RoundedRectangle(cornerRadius: 4, style: .continuous).fill(colour.opacity(isCurrent ? 0.4 : 0.85))
                        if isCurrent {
                            GeometryReader { bar in
                                Rectangle()
                                    .fill(colour)
                                    .frame(width: bar.size.width * Double(position - block.startSec) / Double(max(1, block.durationSec)))
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }
                    }
                    .overlay(RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .stroke(isCurrent ? fill : .clear, lineWidth: 2.5))
                    .frame(width: max(4, (proxy.size.width - gaps) * Double(block.durationSec) / total), height: height)
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .accessibilityElement()
        .accessibilityLabel("Coming blocks")
        .accessibilityValue("\(blocks.count) blocks in the next \(WorkoutBarBlocks.horizonSec / 60) minutes")
    }
}

#Preview("Ride workout bar") {
    let template = WorkoutLibrary.templates(in: .vo2max)[0]
    let player = WorkoutPlayer(template: template, ftp: 260).previewing(interval: 1, seconds: 95)
    return RideWorkoutBar(player: player, ftp: 260, intervalAverage: player.askedWatts)
        .padding(40)
        .background(Theme.World.sky)
}

#Preview("Ride workout bar, off target") {
    let template = WorkoutLibrary.templates(in: .threshold)[0]
    let player = WorkoutPlayer(template: template, ftp: 260).previewing(interval: 1, seconds: 40)
    return VStack(spacing: Theme.Spacing.lg) {
        RideWorkoutBar(player: player, ftp: 260, intervalAverage: (player.askedWatts ?? 200) * 0.8)
        RideWorkoutBar(player: player, ftp: 260, intervalAverage: (player.askedWatts ?? 200) * 1.2)
    }
    .padding(40)
    .background(Theme.World.sky)
}
