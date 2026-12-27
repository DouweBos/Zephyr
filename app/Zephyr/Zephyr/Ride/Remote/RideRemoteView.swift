// Ride/Remote/RideRemoteView.swift
// Zephyr
//
// The iPhone as Zephyr Ride's remote: the Mac's numbers big enough to read from the saddle, and the buttons the
// keyboard has on the Mac (start and pause, the next turn, harder and easier, skip, ERG, end).

import SwiftUI
import ZephyrKit

struct RideRemoteView: View {
    let status: RideRemoteStatus?
    let send: (RideRemoteCommand) -> Void
    let close: () -> Void
    @State private var confirmsFinish = false

    var body: some View {
        NavigationStack {
            Group {
                if let status { content(status) } else { waiting }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background)
            .navigationTitle(status?.title ?? "Ride remote")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", action: close)
                }
            }
        }
        .tint(Theme.accent)
    }

    private var waiting: some View {
        ContentUnavailableView {
            Label("No ride on the Mac", systemImage: "display")
        } description: {
            Text("Open Zephyr Ride on a Mac on the same network and this becomes its remote.")
        }
    }

    private func content(_ status: RideRemoteStatus) -> some View {
        ScrollView {
            VStack(spacing: Theme.Spacing.lg) {
                power(status)
                numbers(status)
                if let riders = status.riders, !riders.isEmpty {
                    RiderListCard(standings: riders, draft: status.draft ?? 0, floating: false, partner: status.partner)
                }
                if let interval = status.interval { intervalCard(interval, isErg: status.isErg) }
                if let junction = status.junction {
                    JunctionCard(name: junction.name, metres: junction.metres, turn: junction.turn) { turn in
                        tap(.turn(turn == junction.turn ? .straight : turn))
                    }
                }
                controls(status)
            }
            .padding(Theme.Spacing.lg)
        }
        .confirmationDialog("End this ride?", isPresented: $confirmsFinish, titleVisibility: .visible) {
            Button("End ride", role: .destructive) { tap(.finish, haptic: .success) }
        } message: {
            Text("The Mac saves it once it's longer than a minute.")
        }
    }

    private func power(_ status: RideRemoteStatus) -> some View {
        VStack(spacing: Theme.Spacing.xs) {
            Text(status.power.map(String.init) ?? "–").font(.metricHero).foregroundStyle(Theme.textPrimary)
            Text(phaseLabel(status)).font(.sectionLabel).foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .card()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Power, \(status.power.map { "\($0) watts" } ?? "no reading"), \(phaseLabel(status))")
    }

    private func phaseLabel(_ status: RideRemoteStatus) -> String {
        switch status.phase {
        case .ready: "Watts · ready to ride"
        case .riding: "Watts"
        case .paused: "Watts · paused"
        case .finished: "Ride finished"
        }
    }

    private func numbers(_ status: RideRemoteStatus) -> some View {
        Grid(horizontalSpacing: Theme.Spacing.md, verticalSpacing: Theme.Spacing.md) {
            GridRow {
                metric("Heart rate", status.heartRate.map(String.init) ?? "–", "bpm")
                metric("Cadence", status.cadence.map(String.init) ?? "–", "rpm")
            }
            GridRow {
                metric("Speed", String(format: "%.1f", status.speed), "km/h")
                metric("Grade", String(format: "%.1f", status.grade * 100), "%")
            }
            GridRow {
                metric("Distance", String(format: "%.1f", status.distance / 1000), "km")
                metric("Time", Format.clock(status.elapsedSec), "")
            }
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

    private func intervalCard(_ interval: RideRemoteStatus.Interval, isErg: Bool) -> some View {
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

    @ViewBuilder private func controls(_ status: RideRemoteStatus) -> some View {
        switch status.phase {
        case .ready:
            Button { tap(.start, haptic: .success) } label: {
                Label("Start riding", systemImage: "play.fill").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        case .riding, .paused:
            VStack(spacing: Theme.Spacing.md) {
                if status.interval != nil {
                    HStack(spacing: Theme.Spacing.md) {
                        control("minus", "Easier") { tap(.easier) }
                        control("plus", "Harder") { tap(.harder) }
                        control("forward.end.fill", "Skip interval") { tap(.skipInterval, haptic: .step) }
                        control(status.isErg ? "lock.fill" : "lock.open", status.isErg ? "ERG on" : "ERG off") { tap(.toggleErg) }
                    }
                }
                HStack(spacing: Theme.Spacing.md) {
                    Button { tap(.togglePause, haptic: .step) } label: {
                        Label(status.phase == .paused ? "Resume" : "Pause",
                              systemImage: status.phase == .paused ? "play.fill" : "pause.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    Button(role: .destructive) { confirmsFinish = true } label: {
                        Label("End", systemImage: "stop.fill").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.bordered)
                }
                .controlSize(.large)
            }
        case .finished:
            EmptyView()
        }
    }

    private func control(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.title3).frame(maxWidth: .infinity, minHeight: 44)
        }
        .buttonStyle(.bordered)
        .accessibilityLabel(label)
    }

    private func tap(_ command: RideRemoteCommand, haptic: Haptics.Kind = .tap) {
        Haptics.play(haptic)
        send(command)
    }
}

/// Floats over the iPhone app while a Mac nearby has Zephyr Ride open.
struct RideRemoteBanner: View {
    let status: RideRemoteStatus
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: Theme.Spacing.md) {
                Image(systemName: "display").font(.title3).foregroundStyle(Theme.accent).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Control your ride on the Mac").font(.rowTitle).foregroundStyle(Theme.textPrimary)
                    Text(status.title).font(.caption).foregroundStyle(Theme.textSecondary).lineLimit(1)
                }
                Spacer(minLength: 0)
                if let power = status.power {
                    Text("\(power) W").font(.metricSmall).foregroundStyle(Theme.textPrimary)
                }
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.textSecondary)
                    .accessibilityHidden(true)
            }
            .padding(Theme.Spacing.md)
            .glass(in: RoundedRectangle(cornerRadius: Theme.Radius.glass), interactive: true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Control your ride on the Mac, \(status.title)")
    }
}

extension RideRemoteStatus {
    static let preview = RideRemoteStatus(
        title: "Over-unders", phase: .riding, power: 262, heartRate: 154, cadence: 91, speed: 33.4, distance: 12_450,
        elapsedSec: 1_520, grade: 0.031,
        interval: .init(label: "Over 105%", targetWatts: 273, secondsLeft: 74, next: "Under 90%", zone: 4, averagePercent: 102),
        junction: .init(name: "Market Square", metres: 640, turn: .left), isErg: true,
        riders: Array(GroupStanding.preview.prefix(6).dropFirst()), draft: 0.34)
}

#Preview("Ride remote") {
    RideRemoteView(status: .preview, send: { _ in }, close: {})
}

extension RideRemoteStatus {
    /// Off the back of a pace partner's group, who's easing up to bring the rider back.
    static let partnerPreview = RideRemoteStatus(
        title: "Polder Loop", phase: .riding, power: 168, heartRate: 138, cadence: 88, speed: 31.2, distance: 8_200,
        elapsedSec: 940, grade: 0.004, riders: GroupStanding.partnerPreview, draft: 0,
        partner: PacePartnerStatus(name: "Ansel Hart", wattsPerKg: 2.5, gapSeconds: 7, isWaiting: true, pace: .endurance))
}

#Preview("Ride remote, pace partner") {
    RideRemoteView(status: .partnerPreview, send: { _ in }, close: {})
}

#Preview("Ride remote, ready") {
    RideRemoteView(status: RideRemoteStatus(title: "Polder Loop", phase: .ready), send: { _ in }, close: {})
}

#Preview("Ride remote, no Mac") {
    RideRemoteView(status: nil, send: { _ in }, close: {})
}

#Preview("Ride remote banner") {
    RideRemoteBanner(status: .preview, open: {}).padding().background(Theme.background)
}
