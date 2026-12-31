// Components/SegmentViews.swift
// Zephyr
//
// Segments on screen: the live pass while riding, the result at the finish line, a ride's efforts on its summary and a
// route's segments with your records.

import SwiftUI
import ZephyrKit

extension Segment.Kind {
    /// Sprints green and climbs red, as their arches are painted; sectors amber.
    var color: Color {
        switch self {
        case .sprint: Theme.success
        case .climb: Theme.danger
        case .sector: Theme.warning
        }
    }

    /// What a finished pass is called in its moment.
    var doneTitle: String {
        switch self {
        case .sprint: "SPRINT"
        case .climb: "KOM"
        case .sector: "SECTOR"
        }
    }
}

enum SegmentFormat {
    /// "1:12.4" under ten minutes, "12:04" over.
    static func time(_ seconds: Double) -> String {
        seconds < 600 ? String(format: "%d:%04.1f", Int(seconds) / 60, seconds.truncatingRemainder(dividingBy: 60))
            : Format.clock(Int(seconds.rounded()))
    }

    /// "+3.2 s" behind, "−1.5 s" ahead.
    static func delta(_ seconds: Double) -> String {
        String(format: "%@%.1f s", seconds >= 0 ? "+" : "−", abs(seconds))
    }

    static func distance(_ metres: Double) -> String {
        metres >= 1000 ? Format.km(metres) : "\(Int((metres / 10).rounded()) * 10) m"
    }

    static func ordinal(_ n: Int) -> String {
        let suffix = (11...13).contains(n % 100) ? "th" : [1: "st", 2: "nd", 3: "rd"][n % 10] ?? "th"
        return "\(n)\(suffix)"
    }
}

/// The pass under way: elapsed, distance to go, your record's ghost and the group's best so far. In a workout, one line.
struct SegmentLiveCard: View {
    let live: SegmentTimer.Live
    let ghost: Double?
    var compact = false

    var body: some View {
        if compact {
            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: live.segment.kind.symbol).foregroundStyle(live.segment.kind.color).accessibilityHidden(true)
                Text(live.segment.name).font(.rowTitle).foregroundStyle(Theme.textPrimary)
                Text(SegmentFormat.time(live.elapsed)).font(.monoCaption).foregroundStyle(Theme.textPrimary)
                ghostText
            }
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.vertical, Theme.Spacing.sm)
            .rideSurface(in: Capsule())
            .accessibilityElement(children: .combine)
        } else {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Label(live.segment.name, systemImage: live.segment.kind.symbol)
                    .font(.rowTitle)
                    .foregroundStyle(live.segment.kind.color)
                HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.md) {
                    Text(SegmentFormat.time(live.elapsed)).font(.metric).foregroundStyle(Theme.textPrimary)
                    Text("\(SegmentFormat.distance(live.metresToGo)) to go").font(.monoCaption).foregroundStyle(Theme.textSecondary)
                }
                ProgressView(value: live.fraction).tint(live.segment.kind.color)
                HStack {
                    ghostText
                    Spacer()
                    if let leader = live.field.first {
                        Text("\(leader.name) \(SegmentFormat.time(leader.seconds))").font(.monoCaption).foregroundStyle(Theme.textSecondary)
                    }
                }
            }
            .padding(Theme.Spacing.md)
            .frame(width: 260, alignment: .leading)
            .rideSurface()
            .accessibilityElement(children: .combine)
        }
    }

    @ViewBuilder private var ghostText: some View {
        if let ghost {
            Text("\(SegmentFormat.delta(ghost)) vs PR").font(.monoCaption).foregroundStyle(ghost <= 0 ? Theme.success : Theme.warning)
        }
    }
}

/// At the finish line, as a moment over the world: what was done, your time, your place on the leaderboard and in the
/// group that rode it with you against your record, and the top five.
struct SegmentResultBanner: View {
    let effort: SegmentEffort
    /// Your best before this effort, if you had one.
    let previousBest: Double?
    /// The engine's leaderboard place and PR, when it had a leaderboard.
    var place: SegmentPlace?
    var compact = false

    private var best: Double? { place?.previousBest ?? previousBest }
    private var isRecord: Bool { place?.pr ?? best.map { effort.seconds < $0 } ?? true }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: effort.kind.symbol)
                    .font(.headline)
                    .foregroundStyle(Theme.onAccent)
                    .frame(width: 34, height: 34)
                    .background(effort.kind.color, in: Circle())
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 0) {
                    Text("\(effort.kind.doneTitle) DONE").font(.sectionLabel).tracking(1.5).foregroundStyle(effort.kind.color)
                    Text(effort.name).font(.cardTitle).foregroundStyle(Theme.textPrimary).lineLimit(1)
                }
                Spacer(minLength: Theme.Spacing.md)
                if effort.erg { Text("ERG").font(.sectionLabel).foregroundStyle(Theme.textSecondary) }
                if let board = SegmentFormat.boardPlace(place) {
                    SegmentBoardPlace(text: board, isRecord: isRecord)
                }
                Text(SegmentFormat.time(effort.seconds)).font(compact ? .metric : .metricLarge).foregroundStyle(Theme.textPrimary)
            }
            Text(verdict).font(.subheadline.weight(.medium)).foregroundStyle(isRecord ? Theme.success : Theme.textSecondary)
            if !compact, !effort.field.isEmpty {
                VStack(spacing: 2) {
                    ForEach(Array(board.enumerated()), id: \.offset) { index, row in
                        HStack {
                            Text("\(index + 1)").font(.monoCaption).foregroundStyle(Theme.textSecondary).frame(width: 18, alignment: .trailing)
                            Text(row.name).font(.subheadline.weight(row.isYou ? .semibold : .regular))
                                .foregroundStyle(row.isYou ? Theme.accent : Theme.textPrimary)
                            Spacer()
                            Text(SegmentFormat.time(row.seconds)).font(.monoCaption).foregroundStyle(Theme.textSecondary)
                        }
                    }
                }
            }
        }
        .padding(Theme.Spacing.md)
        .frame(width: 380, alignment: .leading)
        .rideSurface()
        .accessibilityElement(children: .combine)
    }

    var verdict: String {
        let place = effort.fieldSize > 1 ? " · \(SegmentFormat.ordinal(effort.rank)) of \(effort.fieldSize) in the group" : ""
        guard let previousBest = best else { return "First time timed" + place }
        let delta = effort.seconds - previousBest
        return (delta < 0 ? "New PR, \(String(format: "%.1f", -delta)) s faster" : "\(SegmentFormat.delta(delta)) off your PR") + place
    }

    private struct Row { let name: String, seconds: Double, isYou: Bool }

    /// You and the group, fastest first, up to five rows.
    private var board: [Row] {
        let rows = effort.field.map { Row(name: $0.name, seconds: $0.seconds, isYou: false) }
            + [Row(name: "You", seconds: effort.seconds, isYou: true)]
        return Array(rows.sorted { $0.seconds < $1.seconds }.prefix(5))
    }
}

/// A finished ride's segments: each effort, its place in the group and whether it beat your record.
struct SegmentEffortsCard: View {
    let efforts: [SegmentEffort]
    let history: SegmentHistory

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Segments").font(.headline).foregroundStyle(Theme.textPrimary)
            ForEach(efforts) { effort in
                HStack(spacing: Theme.Spacing.sm) {
                    Image(systemName: effort.kind.symbol).foregroundStyle(effort.kind.color).frame(width: 24).accessibilityHidden(true)
                    Text(effort.name).font(.rowTitle).foregroundStyle(Theme.textPrimary)
                    if isRecord(effort) {
                        Label("PR", systemImage: "trophy.fill").font(.sectionLabel).foregroundStyle(Theme.success)
                    }
                    if effort.erg { Text("ERG").font(.sectionLabel).foregroundStyle(Theme.textSecondary) }
                    Spacer()
                    if effort.fieldSize > 1 {
                        Text("\(SegmentFormat.ordinal(effort.rank)) of \(effort.fieldSize)").font(.monoCaption).foregroundStyle(Theme.textSecondary)
                    }
                    Text(SegmentFormat.time(effort.seconds)).font(.monoCaption).foregroundStyle(Theme.textPrimary)
                }
                .accessibilityElement(children: .combine)
            }
        }
    }

    /// Faster than every earlier ride's effort and this ride's earlier laps.
    private func isRecord(_ effort: SegmentEffort) -> Bool {
        let earlier = efforts.filter { $0.segmentID == effort.segmentID && $0.startSec < effort.startSec }.map(\.seconds)
        let before = earlier + history.efforts(on: effort.segmentID).map(\.effort.seconds)
        return before.allSatisfy { effort.seconds < $0 }
    }
}

/// A route's segments in the order ridden, with your record on each.
struct RouteSegmentsCard: View {
    let segments: [RouteSegment]
    let history: SegmentHistory

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Segments").font(.headline).foregroundStyle(Theme.textPrimary)
            ForEach(segments, id: \.startM) { placed in
                HStack(spacing: Theme.Spacing.sm) {
                    Image(systemName: placed.segment.kind.symbol).foregroundStyle(placed.segment.kind.color).frame(width: 24)
                        .accessibilityHidden(true)
                    Text(placed.segment.name).font(.rowTitle).foregroundStyle(Theme.textPrimary)
                    Text("at \(Format.km(placed.startM))").font(.caption).foregroundStyle(Theme.textSecondary)
                    Spacer()
                    Text(figures(placed.segment)).font(.monoCaption).foregroundStyle(Theme.textSecondary)
                    Text(record(placed.segment)).font(.monoCaption).foregroundStyle(Theme.textPrimary).frame(minWidth: 70, alignment: .trailing)
                }
                .accessibilityElement(children: .combine)
            }
            Text("Timed for you and the group, in ERG too; your best on each is your PR.")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
        .card()
    }

    private func figures(_ segment: Segment) -> String {
        let length = SegmentFormat.distance(segment.lengthM)
        return segment.kind == .climb ? "\(length) · \(String(format: "%.1f%%", segment.averageGrade * 100))" : length
    }

    private func record(_ segment: Segment) -> String {
        history.personalRecord(on: segment.id).map { "PR \(SegmentFormat.time($0.effort.seconds))" } ?? "No PR yet"
    }
}

extension SegmentEffort {
    static let preview = SegmentEffort(segmentID: "beacon-hill", name: "Beacon Hill", kind: .climb, lengthM: 1610, seconds: 371.4,
                                       startSec: 900, avgPower: 292, erg: false, splits: (0...10).map { Double($0) * 37 },
                                       field: [FieldTime(name: "Mara Kessel", seconds: 362.0), FieldTime(name: "Joost Verhagen", seconds: 380.2)])
}

#Preview("Segment live and result") {
    let segment = WorldMap.aeolia.segments.first { $0.id == "beacon-hill" } ?? WorldMap.aeolia.segments[0]
    let live = SegmentTimer.Live(segment: segment, elapsed: 192.3, metresToGo: 780, fraction: 0.52,
                                 field: [FieldTime(name: "Mara Kessel", seconds: 362)])
    VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
        SegmentLiveCard(live: live, ghost: -3.2)
        SegmentLiveCard(live: live, ghost: 2.4, compact: true)
        SegmentHeadToHeadCard(race: .preview)
        SegmentResultBanner(effort: .preview, previousBest: 380, place: SegmentPlace(place: 20, size: 75, pr: true, previousBest: 380))
        SegmentResultBanner(effort: .preview, previousBest: 360, place: SegmentPlace(place: 31, size: 75, pr: false, previousBest: 360),
                            compact: true)
    }
    .padding()
    .background(Theme.background)
}

#Preview("Route segments") {
    RouteSegmentsCard(segments: EngineRoutes.route(id: "three-walls")?.segments ?? [], history: SegmentHistory(activities: []))
        .padding()
        .background(Theme.background)
}
