// Ride/RideWorkoutCard.swift
// Zephyr
//
// A workout ridden in the world: the interval with its zone-coloured target, how the interval's average is tracking,
// the countdown and what's next, over the whole workout's profile with a playhead.

import SwiftUI
import ZephyrKit

struct RideWorkoutCard: View {
    let player: WorkoutPlayer
    let steps: [WorkoutStep]
    let ftp: Double
    /// The rider's average so far in this interval.
    let intervalAverage: Double?
    @Environment(\.floatsOverWorld) private var floats

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(alignment: .top, spacing: Theme.Spacing.xl) {
                current
                tracking
                column("Left", Format.clock(player.timeLeftInInterval))
                if let next = player.next {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Next").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                        Text(next.label).font(.rowTitle).foregroundStyle(Theme.textPrimary)
                        Text(Self.nextTarget(next, watts: player.nextTargetWatts))
                            .font(.monoCaption)
                            .foregroundStyle(Theme.zone(next.target(at: 0) / ftp))
                    }
                }
                Spacer(minLength: 0)
                column("Workout left", Format.clock(player.timeLeft))
            }
            WorkoutProfileView(steps: steps, position: player.position, height: 30)
            if let cue = player.cue {
                Label(cue, systemImage: "text.bubble").font(.callout.weight(.medium)).foregroundStyle(Theme.textPrimary)
            }
            if let note = Self.note(player.ergStatus) { Text(note).font(.caption).foregroundStyle(Theme.warning) }
        }
        .padding(Theme.Spacing.md)
        .frame(maxWidth: floats ? 760 : .infinity)
        .rideSurface()
        .accessibilityElement(children: .combine)
    }

    private var current: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: Theme.Spacing.xs) {
                Text(player.current?.label ?? "Done").font(.rowTitle).foregroundStyle(Theme.textPrimary)
                if let index = player.currentIndex {
                    Text("\(index + 1) of \(player.intervals.count)").font(.monoCaption).foregroundStyle(Theme.textSecondary)
                }
                if player.ergStatus == .holding {
                    Text("ERG").font(.sectionLabel).foregroundStyle(Theme.accent).accessibilityLabel("ERG holds the target")
                }
            }
            Text(currentTarget)
                .font(.metricLarge)
                .foregroundStyle(player.current?.freeRide == true ? Theme.textPrimary : Theme.zone(zoneFraction))
            if let guide = player.guideWatts {
                Text("About \(guide) W as a guide").font(.monoCaption).foregroundStyle(Theme.textSecondary)
            }
            if let cadence = player.current?.cadence {
                Text("\(cadence) rpm").font(.monoCaption).foregroundStyle(Theme.textSecondary)
            }
        }
    }

    /// The interval's average against its target, green within 10%.
    @ViewBuilder private var tracking: some View {
        if let average = intervalAverage, let asked = player.askedWatts, asked > 0 {
            let ratio = average / asked
            VStack(alignment: .leading, spacing: 2) {
                Text("Interval avg").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                Text("\(Int(average.rounded())) W").font(.metric)
                    .foregroundStyle(WorkoutCompliance.band.contains(ratio) ? Theme.success : Theme.warning)
                Text("\(Int((ratio * 100).rounded()))% of target").font(.monoCaption).foregroundStyle(Theme.textSecondary)
            }
        }
    }

    private var currentTarget: String {
        if let watts = player.targetWatts { return "\(watts) W" }
        if player.current?.freeRide == true { return "Free ride" }
        return player.guideWatts != nil ? "By feel" : "All out"
    }

    static func nextTarget(_ next: ResolvedInterval, watts: Int?) -> String {
        if next.freeRide { return "Free ride" }
        if next.maxSustainable { return "By feel" }
        return watts.map { "\($0) W" } ?? "All out"
    }

    private var zoneFraction: Double { (player.askedWatts ?? 0) / ftp }

    private func column(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.sectionLabel).foregroundStyle(Theme.textSecondary)
            Text(value).font(.metric).foregroundStyle(Theme.textPrimary)
        }
    }

    /// Why the trainer isn't holding the target: the world's road takes over.
    static func note(_ status: WorkoutPlayer.ErgStatus) -> String? {
        switch status {
        case .holding, .paused: nil
        case .off: "Riding the road"
        case .allOut: "All out: riding the road"
        case .freeRide: "Free ride: riding the road"
        case .maxSustainable: "Maximal sustainable effort: riding the road"
        case .eased: "Cadence low: ERG eased, riding the road"
        }
    }
}

#Preview("Ride workout card") {
    let template = WorkoutLibrary.templates(in: .vo2max)[0]
    var player = WorkoutPlayer(template: template, ftp: 260)
    player.skipInterval()
    player.advance(by: 95)
    return RideWorkoutCard(player: player, steps: template.steps(for: .indoor), ftp: 260, intervalAverage: 291)
        .padding()
        .frame(width: 900)
        .background(Theme.background)
}

#Preview("Ride workout card, maximal sustainable") {
    let template = WorkoutLibrary.templates(in: .vo2max)[0].atMaxSustainableEffort()
    var player = WorkoutPlayer(template: template, ftp: 260)
    player.skipInterval()
    player.advance(by: 95)
    return RideWorkoutCard(player: player, steps: template.steps(for: .indoor), ftp: 260, intervalAverage: 301)
        .padding()
        .frame(width: 900)
        .background(Theme.background)
}

#Preview("Ride workout card, ERG off") {
    let template = WorkoutLibrary.templates(in: .threshold)[0]
    var player = WorkoutPlayer(template: template, ftp: 260)
    player.skipInterval()
    player.toggleErg()
    return RideWorkoutCard(player: player, steps: template.steps(for: .indoor), ftp: 260, intervalAverage: 214)
        .padding()
        .frame(width: 900)
        .background(Theme.background)
}
