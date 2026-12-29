// Ride/Events/RaceWatchViews.swift
// Zephyr
//
// Watching the rest of a race after your line: the offer under the finish card, then a card naming who the camera
// follows with the ways to change it, and the results filling in live, each name a way to watch that rider.

import SwiftUI
import ZephyrKit

/// "Watch the rest of the race", once you're over the line with riders still racing.
struct WatchRaceButton: View {
    let watch: () -> Void

    var body: some View {
        Button(action: watch) {
            Label("Watch the rest of the race", systemImage: "eye").frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .frame(width: 300)
        .accessibilityHint("The camera follows the field to the line; your ride stays as it was at your finish.")
    }
}

/// Over the world while watching: who's followed on the left, the results on the right.
struct RaceWatchOverlay: View {
    let ride: ZephyrRideSession

    var body: some View {
        if let status = ride.watchStatus {
            HStack(alignment: .top) {
                RaceWatchCard(status: status, hasRivals: !ride.rivalIDs.isEmpty, camera: ride.camera, follow: { ride.watchRace($0) },
                              setCamera: { ride.setCamera($0) }, done: { ride.stopWatching() })
                Spacer()
                RaceWatchResults(status: status) { ride.watchRace(.rider($0)) }
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }
}

/// Who the camera follows and why, how far they have to go, and the targets, cameras and Done.
struct RaceWatchCard: View {
    let status: RaceWatchStatus
    var hasRivals = true
    var camera = RideCamera.chase
    var follow: (WatchTarget) -> Void = { _ in }
    var setCamera: (RideCamera) -> Void = { _ in }
    var done: () -> Void = {}

    static let cameras: [RideCamera] = [.chase, .high, .side, .roadside, .drone]

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Label("Watching", systemImage: "eye").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
            Text(status.riderName ?? "The field").font(.title3.bold()).foregroundStyle(Theme.textPrimary).lineLimit(1)
            Text(Self.line(status)).font(.monoCaption).foregroundStyle(Theme.textSecondary)
            HStack(spacing: Theme.Spacing.xs) {
                target(.leader, "Leader", "flag.fill")
                target(.rival, "Rival", "star.fill").disabled(!hasRivals)
                target(.nextToFinish, "Next in", "flag.checkered")
            }
            HStack(spacing: Theme.Spacing.xs) {
                ForEach(Self.cameras, id: \.self) { shot in
                    Button { setCamera(shot) } label: { Image(systemName: shot.symbol).frame(width: 22) }
                        .buttonStyle(.bordered)
                        .tint(shot == camera ? Theme.accent : nil)
                        .accessibilityLabel("\(shot.title) camera")
                }
            }
            .controlSize(.small)
            Button(action: done) { Text("Done").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                .accessibilityHint("Ends the ride at your finish and shows its summary.")
        }
        .padding(Theme.Spacing.md)
        .frame(width: 280, alignment: .leading)
        .rideSurface()
    }

    private func target(_ target: WatchTarget, _ title: String, _ symbol: String) -> some View {
        Button { follow(target) } label: { Label(title, systemImage: symbol) }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .tint(status.target == target ? Theme.accent : nil)
            .accessibilityLabel(target == .rival ? "Watch your next rival" : "Watch the \(title.lowercased())")
    }

    /// "Leader · 3rd on the road · 2.4 km to go", or over the line with their place.
    static func line(_ status: RaceWatchStatus) -> String {
        let place = status.place.map { EventResult.ordinal($0) }
        guard !status.finished else { return [status.target.title, place.map { "finished \($0)" }].compactMap { $0 }.joined(separator: " · ") }
        return [status.target.title, place.map { "\($0) on the road" }, status.metresToGo.map { "\(Format.km($0)) to go" }]
            .compactMap { $0 }.joined(separator: " · ")
    }
}

/// The race's results as they come in: over the line with their times, the rest with the distance left.
struct RaceWatchResults: View {
    let status: RaceWatchStatus
    var watch: (Int) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Label("Results", systemImage: "list.number").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                Spacer()
                Text(status.isOver ? "All in" : "\(status.racing) on the road").font(.monoCaption).foregroundStyle(Theme.textSecondary)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 2) { ForEach(status.rows) { row in self.row(row).id(row.id) } }
                }
                .frame(maxHeight: 420)
                .onChange(of: status.riderID) { if let id = status.riderID { withAnimation { proxy.scrollTo(id, anchor: .center) } } }
            }
        }
        .padding(Theme.Spacing.md)
        .frame(width: 300)
        .rideSurface()
    }

    private func row(_ row: WatchRow) -> some View {
        Button { if !row.isYou { watch(row.id) } } label: {
            HStack(spacing: Theme.Spacing.sm) {
                Text("\(row.place)").font(.monoCaption).frame(width: 24, alignment: .trailing)
                if row.isWatched {
                    Image(systemName: "eye.fill").foregroundStyle(Theme.accent).accessibilityHidden(true)
                } else if row.isRival {
                    Image(systemName: "star.fill").foregroundStyle(Theme.accent).accessibilityHidden(true)
                }
                Text(row.isYou ? "You" : row.name).font(row.isYou || row.isWatched ? .caption.weight(.semibold) : .caption).lineLimit(1)
                if let category = row.category { Text(category.rawValue).font(.monoCaption).foregroundStyle(Theme.textSecondary) }
                Spacer()
                Text(row.seconds.map { Format.clock(Int($0)) } ?? Format.km(row.metresToGo)).font(.monoCaption)
                    .foregroundStyle(row.seconds == nil ? Theme.textSecondary : Theme.textPrimary)
            }
            .foregroundStyle(row.isYou || row.isWatched ? Theme.accent : Theme.textPrimary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(row.isYou)
        .accessibilityLabel(Self.label(row))
    }

    static func label(_ row: WatchRow) -> String {
        let name = row.isYou ? "You" : row.name
        let state = row.seconds.map { "finished in \(Format.clock(Int($0)))" } ?? "\(Format.km(row.metresToGo)) to go"
        return "\(EventResult.ordinal(row.place)), \(name), \(state)\(row.isWatched ? ", watching" : "")"
    }
}

/// The companion while the Mac watches: who it follows and the results so far, read-only.
struct RaceWatchCompanionCard: View {
    let status: RaceWatchStatus

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Label("Watching on the Mac", systemImage: "eye").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
            Text(status.riderName ?? "The field").font(.title3.bold()).foregroundStyle(Theme.textPrimary)
            Text(RaceWatchCard.line(status)).font(.monoCaption).foregroundStyle(Theme.textSecondary)
            Divider()
            ForEach(status.rows) { row in
                HStack(spacing: Theme.Spacing.sm) {
                    Text("\(row.place)").font(.monoCaption).frame(width: 24, alignment: .trailing)
                    if row.isWatched { Image(systemName: "eye.fill").accessibilityHidden(true) }
                    Text(row.isYou ? "You" : row.name).font(.caption).lineLimit(1)
                    Spacer()
                    Text(row.seconds.map { Format.clock(Int($0)) } ?? Format.km(row.metresToGo)).font(.monoCaption)
                }
                .foregroundStyle(row.isYou || row.isWatched ? Theme.accent : Theme.textPrimary)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(RaceWatchResults.label(row))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

extension RaceWatchStatus {
    /// Ines Duarte leading with 2.4 km to go, four over the line, you among them.
    static let preview: RaceWatchStatus = {
        let names = ["Femke Bos", "Gael Moreau", "You", "Ines Duarte", "Kenji Morita", "Emre Aslan", "Liv Berg", "Mateo Silva"]
        let rows = names.enumerated().map { k, name in
            WatchRow(id: k + 1, place: k + 1, name: name, category: .c, seconds: k < 3 ? 1450 + Double(k) * 6 : nil,
                     metresToGo: k < 3 ? 0 : Double(k - 2) * 800, isYou: name == "You", isRival: name == "Kenji Morita",
                     isWatched: name == "Ines Duarte")
        }
        return RaceWatchStatus(target: .leader, riderID: 4, riderName: "Ines Duarte", place: 4, metresToGo: 800, finished: false,
                               racing: 5, rows: rows)
    }()
}

#Preview("Watching the race") {
    HStack(alignment: .top) {
        VStack(spacing: Theme.Spacing.md) {
            RaceWatchCard(status: .preview)
            WatchRaceButton {}
        }
        RaceWatchResults(status: .preview)
    }
    .padding()
    .environment(\.floatsOverWorld, false)
}
