// Ride/Remote/RideRemoteCards.swift
// Zephyr
//
// The iPhone remote's ride cards: the segment under way with its timer and gap to your record, the result at the line,
// the next segment, the interval, and the lap and workout actions.

import SwiftUI
import ZephyrKit

/// The segment: the pass under way, else the result for as long as the Mac shows it, with the next one underneath.
struct RemoteSegmentCard: View {
    let live: RideRemoteStatus.SegmentLive?
    let result: RideRemoteStatus.SegmentResult?
    let next: RideRemoteStatus.SegmentAhead?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            if let live {
                HStack {
                    Label(live.name, systemImage: live.kind.symbol).font(.cardTitle).foregroundStyle(live.kind.color)
                    Spacer()
                    Text(SegmentFormat.time(live.elapsedSec)).font(.metric).foregroundStyle(Theme.textPrimary)
                }
                HStack {
                    Text("\(SegmentFormat.distance(live.metresToGo)) to go").font(.monoCaption).foregroundStyle(Theme.textSecondary)
                    Spacer()
                    if let delta = live.deltaToRecord {
                        Text("\(SegmentFormat.delta(delta)) vs PR").font(.monoCaption)
                            .foregroundStyle(delta <= 0 ? Theme.success : Theme.warning)
                    }
                }
            } else if let result {
                HStack {
                    Label(result.name, systemImage: result.isRecord ? "trophy.fill" : result.kind.symbol)
                        .font(.cardTitle)
                        .foregroundStyle(result.isRecord ? Theme.success : result.kind.color)
                    Spacer()
                    Text(SegmentFormat.time(result.seconds)).font(.metric).foregroundStyle(Theme.textPrimary)
                }
                Text(Self.verdict(result)).font(.caption).foregroundStyle(Theme.textSecondary)
            }
            if let next {
                if live != nil || result != nil { Divider() }
                Label("Next: \(next.name) in \(SegmentFormat.distance(next.metres))", systemImage: next.kind.symbol)
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityElement(children: .combine)
    }

    static func verdict(_ result: RideRemoteStatus.SegmentResult) -> String {
        let place = result.fieldSize > 1 ? " · \(SegmentFormat.ordinal(result.rank)) of \(result.fieldSize)" : ""
        guard let best = result.previousBest else { return "First time timed" + place }
        let delta = result.seconds - best
        return (delta < 0 ? "New PR, \(String(format: "%.1f", -delta)) s faster" : "\(SegmentFormat.delta(delta)) off your PR") + place
    }
}

/// The interval: its label and time left, the target in its zone colour with the average so far, and the next.
struct RemoteIntervalCard: View {
    let interval: RideRemoteStatus.Interval
    let isErg: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Text(interval.label).font(.cardTitle).foregroundStyle(Theme.textPrimary)
                Spacer()
                Text(Format.clock(interval.secondsLeft)).font(.metric).foregroundStyle(Theme.textPrimary)
            }
            HStack {
                Text(interval.targetWatts.map { "\($0) W" + (isErg && interval.note == nil ? " · ERG" : "") } ?? "All out")
                    .font(.metric).foregroundStyle(interval.zone.map { Theme.zone(index: $0) } ?? Theme.accent)
                if let percent = interval.averagePercent {
                    Text("avg \(percent)%").font(.monoCaption)
                        .foregroundStyle(WorkoutCompliance.band.contains(Double(percent) / 100) ? Theme.success : Theme.warning)
                }
                Spacer()
                if let next = interval.next {
                    Text("Next: \(next)").font(.caption).foregroundStyle(Theme.textSecondary)
                }
            }
            if let note = interval.note { Text(note).font(.caption).foregroundStyle(Theme.warning) }
        }
        .card()
        .accessibilityElement(children: .combine)
    }
}

/// A lap, and switching between a workout and free riding: back to free ride in a workout, today's ride when free.
struct RemoteRideActions: View {
    let status: RideRemoteStatus
    let tap: (RideRemoteCommand) -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            Button { tap(.lap) } label: {
                Label("New lap", systemImage: "flag").frame(maxWidth: .infinity)
            }
            .accessibilityLabel("New lap")
            if status.inWorkout == true {
                Button { tap(.freeRide) } label: {
                    Label("Free ride", systemImage: "road.lanes").frame(maxWidth: .infinity)
                }
                .accessibilityLabel("Back to free ride")
            } else if let today = status.todaysWorkout {
                Button { tap(.startTodaysWorkout) } label: {
                    Label(today, systemImage: "play.fill").lineLimit(1).frame(maxWidth: .infinity)
                }
                .accessibilityLabel("Start today's workout, \(today)")
            }
        }
        .buttonStyle(.bordered)
        .controlSize(.large)
    }
}

#Preview("Remote segment, live and next") {
    RemoteSegmentCard(live: RideRemoteStatus.segmentPreview.segment, result: nil, next: RideRemoteStatus.segmentPreview.nextSegment)
        .padding()
        .background(Theme.background)
}

#Preview("Remote segment, result") {
    RemoteSegmentCard(live: nil, result: .init(name: "Beacon Hill", kind: .climb, seconds: 312.4, previousBest: 320, rank: 2, fieldSize: 6),
                      next: nil)
        .padding()
        .background(Theme.background)
}
