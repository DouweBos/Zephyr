// Ride/HUD/RideMoments.swift
// Zephyr
//
// Short banners over the upper middle of the world: a climb starting, a segment's line, a race's gun. One at a time,
// the newest replacing the one showing; they slide in, hold and go, and never take a click.

import SwiftUI
import ZephyrKit

/// A climb whose foot the rider has just ridden onto.
struct ClimbMoment: Equatable {
    let startM: Double
    let name: String
    let lengthM: Double
    let averageGrade: Double

    /// The first stretch of a climb that announces it.
    static let footM = 200.0

    /// The climb under the rider within its first 200 m, if they rode onto it rather than starting part way up. Its foot
    /// is where its climb segment's timing starts, when that comes before the road tips up.
    static func at(route: Route, distance: Double, ridden: Double) -> ClimbMoment? {
        let d = route.wrap(distance)
        for climb in route.climbs {
            let segment = route.segments.first { $0.segment.kind == .climb && $0.startM < climb.endM && $0.endM > climb.startM - 300 }
            let foot = min(climb.startM, segment?.startM ?? climb.startM)
            guard d >= foot, d < foot + footM, d < climb.endM else { continue }
            guard ridden >= d - foot else { return nil }
            return ClimbMoment(startM: foot, name: segment?.segment.name ?? "Climb", lengthM: climb.lengthM,
                               averageGrade: climb.averageGrade)
        }
        return nil
    }

    var figures: String { "\(Format.km(lengthM)) · \(String(format: "%.1f", averageGrade * 100))%" }
}

/// A race's last seconds in the pen, then the gun.
enum RaceCountdown {
    static let fromSeconds = 5.0
    static let goSeconds = 1.5

    /// "5" to "1" in the pen's last five seconds; nil before then and once it's over.
    static func label(penSeconds: Double?) -> String? {
        guard let s = penSeconds, s > 0, s <= fromSeconds else { return nil }
        return "\(Int(s.rounded(.up)))"
    }
}

/// The moment banner: a symbol in its colour, a small title over a name, a figure line.
struct RideMomentBanner: View {
    let symbol: String
    let tint: Color
    let eyebrow: String
    let title: String
    let detail: String

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            Image(systemName: symbol)
                .font(.title2.weight(.semibold))
                .foregroundStyle(Theme.onAccent)
                .frame(width: 48, height: 48)
                .background(tint, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(eyebrow).font(.sectionLabel).tracking(1.5).foregroundStyle(tint)
                Text(title).font(.pageTitle).foregroundStyle(Theme.textPrimary).lineLimit(1)
                Text(detail).font(.metricSmall).foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Spacing.lg)
        .padding(.vertical, Theme.Spacing.md)
        .frame(width: 380)
        .hudPanel(in: RoundedRectangle(cornerRadius: Theme.Radius.glass, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// The pen's last seconds and the gun, in the hero numerals.
struct RaceCountdownMoment: View {
    let label: String

    var body: some View {
        Text(label)
            .font(.system(size: 120, weight: .heavy, design: .rounded).monospacedDigit())
            .foregroundStyle(label == "GO" ? Theme.success : Theme.textPrimary)
            .frame(minWidth: 180)
            .padding(.horizontal, Theme.Spacing.xl)
            .hudPanel(in: RoundedRectangle(cornerRadius: Theme.Radius.glass, style: .continuous))
            .contentTransition(.numericText(countsDown: true))
            .accessibilityLabel(label == "GO" ? "Go" : "\(label) seconds to the start")
            .accessibilityAddTraits(.updatesFrequently)
    }
}

/// What the moments slot shows: the newest of the climb's foot, a segment's line and the gun.
struct RideMomentsSlot: View {
    let ride: ZephyrRideSession
    private enum Moment: Equatable {
        case climb(ClimbMoment)
        case segment(SegmentEffort, SegmentPlace?)
        case go
    }

    @State private var moment: Moment?
    @State private var shownAt = Date.distantPast
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack {
            if ride.announcement?.kind == .levelUp {
                // The level-up is its own moment, shown by the announcements over this slot.
                EmptyView()
            } else if let moment {
                content(moment)
                    .id(shownAt)
                    .transition(reduceMotion ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.45, bounce: 0.2), value: moment)
        .allowsHitTesting(false)
        .onChange(of: climb) { _, climb in if let climb { show(.climb(climb), for: 6) } }
        .onChange(of: ride.segmentResult?.id) { _, id in
            if id != nil, let result = ride.segmentResult { show(.segment(result, ride.segmentPlace), for: ride.isInWorkout ? 4 : 5) }
        }
        .onChange(of: ride.penSeconds) { before, now in
            if let before, before > 0, (now ?? 0) <= 0 { show(.go, for: RaceCountdown.goSeconds) }
        }
    }

    /// Read on the HUD's once-a-second refresh: the ride's distance itself isn't observed.
    private var climb: ClimbMoment? {
        _ = ride.recorder.seconds
        return ClimbMoment.at(route: ride.route, distance: ride.distance, ridden: ride.ridden)
    }

    @ViewBuilder private func content(_ moment: Moment) -> some View {
        switch moment {
        case .climb(let climb):
            RideMomentBanner(symbol: "mountain.2.fill", tint: Theme.danger, eyebrow: "CLIMB", title: climb.name, detail: climb.figures)
        case .segment(let effort, let place):
            SegmentResultBanner(effort: effort, previousBest: ride.previousBest(on: effort.segmentID, before: effort), place: place,
                                compact: ride.isInWorkout)
        case .go:
            RaceCountdownMoment(label: "GO")
        }
    }

    private func show(_ next: Moment, for seconds: Double) {
        let at = Date.now
        shownAt = at
        moment = next
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            if shownAt == at { moment = nil }
        }
    }
}

#Preview("Ride moments") {
    VStack(spacing: Theme.Spacing.lg) {
        RideMomentBanner(symbol: "mountain.2.fill", tint: Theme.danger, eyebrow: "CLIMB", title: "Alpe d'Huez",
                         detail: ClimbMoment(startM: 0, name: "Alpe d'Huez", lengthM: 12_600, averageGrade: 0.081).figures)
        SegmentResultBanner(effort: .preview, previousBest: 380, place: SegmentPlace(place: 20, size: 75, pr: true, previousBest: 380))
        HStack {
            RaceCountdownMoment(label: "3")
            RaceCountdownMoment(label: "GO")
        }
    }
    .padding(40)
    .background(Theme.World.sky)
}
