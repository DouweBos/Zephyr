// ZephyrWidgets/CompanionLiveActivity.swift
// Zephyr
//
// The Mac's ride on the iPhone's lock screen and in the Dynamic Island: power, the interval with its target and time
// left, the distance and the ride's time. The clocks count by themselves between the app's updates.

import ActivityKit
import SwiftUI
import WidgetKit
import ZephyrKit

struct CompanionLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: CompanionActivityAttributes.self) { context in
            CompanionLockScreen(state: context.state, isStale: context.isStale)
                .activityBackgroundTint(Theme.surface)
                .activitySystemActionForegroundColor(Theme.textPrimary)
        } dynamicIsland: { context in
            let state = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    CompanionPower(state: state, font: .metricLarge).padding(.leading, Theme.Spacing.xs)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    if let interval = state.interval {
                        CompanionCountdown(interval: interval).font(.metricLarge).foregroundStyle(Theme.zone(index: interval.zone ?? 1))
                            .multilineTextAlignment(.trailing).frame(maxWidth: 96, alignment: .trailing)
                    }
                }
                DynamicIslandExpandedRegion(.center) {
                    Text(state.interval?.label ?? state.title).font(.rowTitle).lineLimit(1)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    CompanionFooter(state: state, isStale: context.isStale)
                }
            } compactLeading: {
                CompanionPower(state: state, font: .metricSmall)
            } compactTrailing: {
                Group {
                    if let interval = state.interval {
                        CompanionCountdown(interval: interval).foregroundStyle(Theme.zone(index: interval.zone ?? 1))
                    } else {
                        CompanionElapsed(state: state)
                    }
                }
                .font(.metricSmall).multilineTextAlignment(.trailing).frame(maxWidth: 52)
            } minimal: {
                Text(state.power.map(String.init) ?? "–").font(.metricSmall).minimumScaleFactor(0.6)
            }
            .keylineTint(Theme.accent)
        }
    }
}

struct CompanionLockScreen: View {
    let state: CompanionLiveState
    let isStale: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(spacing: Theme.Spacing.xs) {
                Image(systemName: "bicycle").foregroundStyle(Theme.accent).accessibilityHidden(true)
                Text(state.title).font(.cardTitle).foregroundStyle(Theme.textPrimary).lineLimit(1)
                Spacer(minLength: 0)
                Text(badge).font(.monoCaption).foregroundStyle(state.phase == .paused ? Theme.warning : Theme.textSecondary)
            }
            HStack(alignment: .firstTextBaseline) {
                CompanionPower(state: state, font: .metricLarge)
                Spacer(minLength: Theme.Spacing.md)
                if let interval = state.interval {
                    VStack(alignment: .trailing, spacing: 2) {
                        CompanionCountdown(interval: interval).font(.metricLarge).foregroundStyle(Theme.textPrimary)
                            .multilineTextAlignment(.trailing)
                        Text(interval.label).font(.rowTitle).foregroundStyle(Theme.textPrimary).lineLimit(1)
                        Text(interval.targetWatts.map { "\($0) W" } ?? "All out").font(.monoCaption)
                            .foregroundStyle(Theme.zone(index: interval.zone ?? 1))
                    }
                }
            }
            CompanionFooter(state: state, isStale: isStale)
        }
        .padding(Theme.Spacing.lg)
    }

    private var badge: String {
        switch state.phase {
        case .ready: "Ready"
        case .paused: "Paused"
        case .finished: "Finished"
        case .riding: state.interval.map { $0.isErg ? "ERG" : "SIM" } ?? "Riding"
        }
    }
}

/// Watts now, or the ride's normalized power once finished.
struct CompanionPower: View {
    let state: CompanionLiveState
    let font: Font

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 2) {
            Text(state.power.map(String.init) ?? "–").font(font).foregroundStyle(Theme.textPrimary)
            Text(state.phase == .finished ? "W NP" : "W").font(.monoCaption).foregroundStyle(Theme.textSecondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(state.phase == .finished ? "Normalized power \(state.power ?? 0) watts" : "\(state.power ?? 0) watts")
    }
}

/// The interval's time left: counting down by itself while riding, held while paused.
struct CompanionCountdown: View {
    let interval: CompanionLiveState.Interval

    var body: some View {
        if let ends = interval.ends {
            Text(timerInterval: Date.now...max(ends, .now), countsDown: true)
        } else {
            Text(CompanionClock.text(interval.secondsLeft))
        }
    }
}

struct CompanionElapsed: View {
    let state: CompanionLiveState

    var body: some View {
        if let started = state.started {
            Text(started, style: .timer)
        } else {
            Text(CompanionClock.text(state.elapsedSec))
        }
    }
}

/// Distance and the ride's time, and what's next; or that the numbers wait for the app.
struct CompanionFooter: View {
    let state: CompanionLiveState
    let isStale: Bool

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Text(String(format: "%.1f km", state.distanceM / 1000))
            CompanionElapsed(state: state).frame(maxWidth: 64, alignment: .leading)
            Spacer(minLength: 0)
            if isStale {
                Text("Open Zephyr to update")
            } else if let next = state.interval?.next {
                Text("Next: \(next)").lineLimit(1)
            }
        }
        .font(.monoCaption)
        .foregroundStyle(Theme.textSecondary)
    }
}

enum CompanionClock {
    static func text(_ seconds: Int) -> String {
        let s = max(0, seconds)
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, s / 60 % 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

extension CompanionLiveState {
    static var preview: CompanionLiveState {
        CompanionLiveState(status: RideRemoteStatus(
            title: "Over-unders", phase: .riding, power: 268, distance: 12_450, elapsedSec: 1_520,
            interval: .init(label: "Over 105%", targetWatts: 273, secondsLeft: 74, next: "Under 90%", zone: 4), isErg: true), now: .now)
    }

    static var pausedPreview: CompanionLiveState {
        var state = preview
        state.phase = .paused
        state.started = nil
        state.interval?.ends = nil
        return state
    }
}

#Preview("Companion live activity", as: .content, using: CompanionActivityAttributes(rideID: "preview")) {
    CompanionLiveActivity()
} contentStates: {
    CompanionLiveState.preview
    CompanionLiveState.pausedPreview
}

#Preview("Companion Dynamic Island", as: .dynamicIsland(.expanded), using: CompanionActivityAttributes(rideID: "preview")) {
    CompanionLiveActivity()
} contentStates: {
    CompanionLiveState.preview
}

#Preview("Companion Dynamic Island, compact", as: .dynamicIsland(.compact), using: CompanionActivityAttributes(rideID: "preview")) {
    CompanionLiveActivity()
} contentStates: {
    CompanionLiveState.preview
}
