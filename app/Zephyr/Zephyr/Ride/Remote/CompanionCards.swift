// Ride/Remote/CompanionCards.swift
// Zephyr
//
// The ride companion's cards: power and the interval now, the map with the riders round you, the numbers and the
// profile ahead, drawn from the Mac's status on the road it sent once.

import SwiftUI
import ZephyrKit

/// Power in the hero numerals with the phase, and in a workout the interval's time left and target beside it.
struct CompanionNowCard: View {
    let status: RideRemoteStatus

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .center, spacing: Theme.Spacing.lg) { power; Spacer(minLength: 0); interval }
            VStack(alignment: .leading, spacing: Theme.Spacing.md) { power; interval }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityElement(children: .combine)
    }

    private var power: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(status.power.map(String.init) ?? "–").font(.metricHero).foregroundStyle(Theme.textPrimary)
                Text("W").font(.monoCaption).foregroundStyle(Theme.textSecondary)
            }
            Text(phase).font(.sectionLabel).foregroundStyle(status.phase == .paused ? Theme.warning : Theme.textSecondary)
        }
    }

    @ViewBuilder private var interval: some View {
        if let interval = status.interval {
            VStack(alignment: .trailing, spacing: 2) {
                Text(interval.label).font(.rowTitle).foregroundStyle(Theme.textPrimary).lineLimit(2)
                Text(Format.clock(interval.secondsLeft)).font(.metricLarge).foregroundStyle(Theme.textPrimary)
                HStack(spacing: Theme.Spacing.xs) {
                    Text(interval.targetText).font(.metric)
                        .foregroundStyle(interval.zone.map { Theme.zone(index: $0) } ?? Theme.accent)
                    // Paused, the trainer is let go either way.
                    if status.phase != .paused {
                        // A rep by feel or all out rides the road even in ERG, as its note says.
                        let holds = status.isErg && interval.note == nil
                        Text(holds ? "ERG" : "SIM").font(.monoCaption).foregroundStyle(Theme.textSecondary)
                            .accessibilityLabel(holds ? "ERG: the workout sets the resistance" : "SIM: the road sets the resistance")
                    }
                }
                if let guide = RideRemoteStatus.guideText(interval.guideWatts) {
                    Text(guide).font(.monoCaption).foregroundStyle(Theme.textSecondary)
                }
            }
        }
    }

    private var phase: String {
        let phase = switch status.phase {
        case .ready: "Ready to ride"
        case .riding: "Riding"
        case .paused: "Paused"
        case .finished: "Ride finished"
        }
        // The lap count, once the rider has started a second, so a tapped Lap shows it landed.
        guard let laps = status.laps, laps > 1, status.phase != .ready else { return phase }
        return "\(phase) · Lap \(laps)"
    }
}

/// The Mac's minimap on the phone, wider and looking up the road: the island, the route with its climbs, segments and
/// hard intervals named, the riders and you.
struct CompanionMapCard: View {
    let course: RideRemoteCourse?
    let status: RideRemoteStatus
    @State private var zoom = MinimapFrame.Zoom.nearby

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Text("MAP").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                Spacer()
                Button {
                    Haptics.play(.tap)
                    zoom = zoom == .nearby ? .route : .nearby
                } label: {
                    Label(zoom == .nearby ? "Whole route" : "Nearby", systemImage: zoom == .nearby ? "map" : "scope").font(.caption)
                }
                .buttonStyle(.bordered)
                .disabled(course == nil)
                .accessibilityLabel(zoom == .nearby ? "Show the whole route" : "Show nearby")
            }
            Group {
                if let course {
                    RideMinimap(route: course.route, distance: course.local(status.position ?? 0), zoom: zoom,
                                pack: (status.pack ?? []).map(course.local), rivals: (status.rivals ?? []).map(course.local),
                                placements: course.placements, style: .companion)
                } else {
                    CompanionPlaceholder(text: "Waiting for the road from the \(status.hostName)")
                }
            }
            .frame(height: 300)
            .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous))
        }
        .card(padding: Theme.Spacing.md)
        .onAppear { MinimapBackdrop.warm() }
    }
}

/// The road just ahead coloured by its gradient, as the Mac's HUD draws it, the workout's intervals on it, and the
/// next climb.
struct CompanionProfileCard: View {
    let course: RideRemoteCourse?
    let status: RideRemoteStatus

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Text("PROFILE AHEAD").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                Spacer()
                if let course, let climb = course.route.climb(near: here(course)) {
                    Text("Climb: \(Format.km(climb.lengthM)) at \(Int((climb.averageGrade * 100).rounded()))%")
                        .font(.monoCaption).foregroundStyle(Theme.warning)
                }
            }
            if let course {
                UpcomingProfileView(route: course.route, position: here(course), placements: course.placements, height: 84)
            } else {
                CompanionPlaceholder(text: "Waiting for the road from the \(status.hostName)").frame(height: 84)
            }
        }
        .card(padding: Theme.Spacing.md)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Profile ahead")
    }

    private func here(_ course: RideRemoteCourse) -> Double { course.local(status.position ?? 0) }
}

/// Heart rate, cadence, speed, gradient, distance and time; one column at the largest text sizes.
struct CompanionNumbers: View {
    let status: RideRemoteStatus
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        let columns = Array(repeating: GridItem(.flexible(), spacing: Theme.Spacing.md), count: typeSize.isAccessibilitySize ? 1 : 2)
        LazyVGrid(columns: columns, spacing: Theme.Spacing.md) {
            metric("Heart rate", status.heartRate.map(String.init) ?? "–", "bpm")
            metric("Cadence", status.cadence.map(String.init) ?? "–", "rpm")
            metric("Speed", String(format: "%.1f", status.speed), "km/h")
            metric("Gradient", String(format: "%.1f", status.grade * 100), "%")
            metric("Distance", String(format: "%.1f", status.distance / 1000), "km")
            metric("Time", Format.clock(status.elapsedSec), "")
        }
    }

    private func metric(_ label: String, _ value: String, _ unit: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.sectionLabel).foregroundStyle(Theme.textSecondary)
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(value).font(.metric).foregroundStyle(Theme.textPrimary)
                Text(unit).font(.monoCaption).foregroundStyle(Theme.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
        .accessibilityElement(children: .combine)
    }
}

/// The virtual gear with its shift buttons, while it sets the Mac's trainer.
struct CompanionGearCard: View {
    let gear: Int
    let shift: (_ up: Bool) -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            Button { shift(false) } label: { Image(systemName: "chevron.down").frame(width: 44, height: 32) }
                .buttonStyle(.bordered)
                .accessibilityLabel("Shift to an easier gear")
            Spacer(minLength: 0)
            VStack(spacing: 0) {
                Text("GEAR").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                HStack(alignment: .firstTextBaseline, spacing: 3) {
                    Text("\(gear)").font(.metric).foregroundStyle(Theme.textPrimary)
                    Text("/ \(VirtualGears.count)").font(.monoCaption).foregroundStyle(Theme.textSecondary)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("Gear \(gear) of \(VirtualGears.count)")
            Spacer(minLength: 0)
            Button { shift(true) } label: { Image(systemName: "chevron.up").frame(width: 44, height: 32) }
                .buttonStyle(.bordered)
                .accessibilityLabel("Shift to a harder gear")
        }
        .card()
    }
}

/// Where the road or the workout will show once the Mac has sent it.
struct CompanionPlaceholder: View {
    let text: String

    var body: some View {
        VStack(spacing: Theme.Spacing.sm) {
            ProgressView()
            Text(text).font(.caption).foregroundStyle(Theme.textSecondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.subtleFill)
    }
}

#Preview("Companion cards") {
    let status = RideRemoteStatus.companionPreview
    ScrollView {
        VStack(spacing: Theme.Spacing.lg) {
            CompanionNowCard(status: status)
            CompanionMapCard(course: .preview, status: status)
            CompanionGearCard(gear: 14) { _ in }
            CompanionNumbers(status: status)
            CompanionProfileCard(course: .preview, status: status)
            CompanionProfileCard(course: nil, status: status)
        }
        .padding()
    }
    .background(Theme.background)
}
