// Ride/Events/RideEventCards.swift
// Zephyr
//
// An event's HUD, over the world or in the flat ride view: the pen's countdown, the race position and gaps, the field
// a group ride or workout rides with, a sprint or KOM line's points, and your finish.

import SwiftUI
import ZephyrKit

extension RideEvent {
    /// "2 laps of 4.1 km", or for a summit finish the distance to the top.
    var course: String {
        isSummitFinish ? "summit finish, \(Format.km(distanceM)) to the top"
            : "\(laps) \(laps == 1 ? "lap" : "laps") of \(Format.km(distanceM / Double(max(laps, 1))))"
    }
}

/// The pen: who's racing what, and the countdown to the gun.
struct EventPenCard: View {
    let event: RideEvent
    let seconds: Double
    let riders: Int
    let category: RaceCategory?
    /// The ride, for picking rivals in a race's pen; nil in previews.
    var ride: ZephyrRideSession?

    var body: some View {
        VStack(spacing: Theme.Spacing.sm) {
            Label(event.kind == .race ? "In the pen" : "Waiting to start", systemImage: event.kind.symbol)
                .font(.sectionLabel)
                .foregroundStyle(Theme.textSecondary)
            Text(event.name).font(.title2.bold()).foregroundStyle(Theme.textPrimary)
            Text(details).font(.monoCaption).foregroundStyle(Theme.textSecondary)
            Text(Format.clock(Int(seconds.rounded(.up)))).font(.metricHero).foregroundStyle(Theme.accent)
                .accessibilityLabel("Starts in \(Int(seconds.rounded(.up))) seconds")
            Text(event.kind == .race ? "Warm up here: the clock starts at the gun, after a neutral roll-out."
                                     : "Warm up here: the ride starts with everyone.")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
            if event.kind == .race, let ride { RivalsButton(ride: ride) }
        }
        .padding(Theme.Spacing.lg)
        .frame(maxWidth: 420)
        .rideSurface()
    }

    private var details: String {
        var parts = event.isSummitFinish ? [event.course, "\(riders) riders"]
            : ["\(event.laps) \(event.laps == 1 ? "lap" : "laps")", Format.km(event.distanceM), "\(riders) riders"]
        if let category, event.kind == .race { parts.append("you race in \(category.rawValue)") }
        if let leader = event.leaderWattsPerKg { parts.append(String(format: "leader %.1f W/kg", leader)) }
        return parts.joined(separator: " · ")
    }
}

/// Your place on the road, the gaps and the race's groups, the distance to the line and your points.
struct RacePositionCard: View {
    let position: RacePosition
    let distanceM: Double
    /// Fixed in the HUD's column; nil fills the companion's width.
    var width: CGFloat? = 280
    /// The ride, for picking rivals from the card; nil on the companion and in previews.
    var ride: ZephyrRideSession?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(alignment: .firstTextBaseline) {
                Text("RACE").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
                if let ride, !position.finished { RivalsButton(ride: ride) }
                Spacer()
                Text("\(EventResult.ordinal(position.place)) of \(position.fieldSize)").font(.metric).foregroundStyle(Theme.textPrimary)
            }
            HStack {
                Text(position.place == 1 ? "Leading" : "Leader +\(Int(position.gapToLeaderSeconds.rounded())) s")
                Spacer()
                if position.finished { Text("Finished") }
            }
            .font(.monoCaption)
            .foregroundStyle(Theme.textSecondary)
            if !position.finished {
                Text(Self.toTheFinish(position)).font(.monoCaption).foregroundStyle(Theme.textSecondary)
            }
            ProgressView(value: max(0, min(1, 1 - position.metresToGo / max(distanceM, 1))))
                .tint(Theme.accent)
                .accessibilityLabel("Race distance done")
            RaceNeighbours(position: position)
            if let rivals = position.rivals, !rivals.isEmpty { RivalGapRows(rivals: rivals) }
            if let dropped = position.droppedSeconds, dropped > 0 {
                Label("Dropped: the bunch is \(Int(dropped.rounded())) s up the road", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.warning)
            }
            ForEach(position.groups.prefix(4)) { group in
                HStack {
                    Text(group.title).font(group.hasYou ? .caption.weight(.semibold) : .caption)
                    Text("\(group.riders)").font(.monoCaption)
                    if group.hasYou { Image(systemName: "person.fill").font(.caption2).accessibilityLabel("You") }
                    Spacer()
                    Text(group.hasYou ? "" : String(format: "%+.0f s", group.gapSeconds)).font(.monoCaption)
                }
                .foregroundStyle(group.hasYou ? Theme.accent : Theme.textPrimary)
                .accessibilityElement(children: .combine)
            }
            if position.sprintPoints + position.komPoints > 0 {
                HStack(spacing: Theme.Spacing.md) {
                    Label("\(position.sprintPoints)", systemImage: "bolt.fill").foregroundStyle(Theme.zone(index: 6))
                    Label("\(position.komPoints)", systemImage: "mountain.2.fill").foregroundStyle(Theme.zone(index: 5))
                }
                .font(.monoCaption)
                .accessibilityLabel("Sprint points \(position.sprintPoints), KOM points \(position.komPoints)")
            }
        }
        .padding(Theme.Spacing.md)
        .frame(width: width)
        .frame(maxWidth: width ?? .infinity, alignment: .leading)
        .rideSurface()
    }

    /// "6.2 km to the finish · about 13 min".
    static func toTheFinish(_ position: RacePosition) -> String {
        let distance = "\(Format.km(position.metresToGo)) to the finish"
        guard let eta = position.etaSeconds else { return distance }
        let minutes = max(1, Int((eta / 60).rounded()))
        return distance + " · about " + (minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(String(format: "%02d", minutes % 60))")
    }
}

/// The named riders just ahead of and behind you, with their gaps.
struct RaceNeighbours: View {
    let position: RacePosition

    var body: some View {
        if position.ahead != nil || position.behind != nil {
            VStack(alignment: .leading, spacing: 2) {
                if let ahead = position.ahead { row("Rider ahead", ahead) }
                if let behind = position.behind { row("Rider behind", behind) }
            }
        }
    }

    private func row(_ title: String, _ rider: RacePosition.Neighbour) -> some View {
        HStack(spacing: Theme.Spacing.xs) {
            Text(title).foregroundStyle(Theme.textSecondary)
            Text(rider.name).foregroundStyle(Theme.textPrimary).lineLimit(1)
            Spacer(minLength: Theme.Spacing.xs)
            Text(RiderListCard.gap(rider.gapSeconds)).font(.monoCaption).foregroundStyle(Theme.textPrimary)
        }
        .font(.caption)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title), \(rider.name), \(Int(abs(rider.gapSeconds).rounded())) seconds \(rider.gapSeconds >= 0 ? "ahead" : "behind")")
    }
}

/// A sprint or KOM line: who took the points, and yours.
struct LineBanner: View {
    let line: LineResult

    var body: some View {
        VStack(spacing: Theme.Spacing.xs) {
            Label("\(line.name) · lap \(line.lap)", systemImage: line.kind == .sprint ? "bolt.fill" : "mountain.2.fill")
                .font(.headline)
                .foregroundStyle(line.kind == .sprint ? Theme.zone(index: 6) : Theme.zone(index: 5))
            HStack(spacing: Theme.Spacing.md) {
                ForEach(Array(line.top.prefix(3).enumerated()), id: \.offset) { index, scorer in
                    Text("\(index + 1). \(scorer.isYou ? "You" : scorer.name) \(scorer.points)")
                        .font(.monoCaption)
                        .foregroundStyle(scorer.isYou ? Theme.accent : Theme.textPrimary)
                }
            }
            if let yours = line.yours, let place = line.top.firstIndex(where: \.isYou) {
                Text("You took \(EventResult.ordinal(place + 1)): \(yours.points) points").font(.caption.weight(.semibold))
                    .foregroundStyle(Theme.accent)
            }
        }
        .padding(Theme.Spacing.md)
        .rideSurface()
        .accessibilityElement(children: .combine)
    }
}

/// Over the line: your place, your category's, the time and the gap, the points, and the top five so far.
struct EventFinishCard: View {
    let result: EventResult
    var width: CGFloat? = 300

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Label("Finished", systemImage: "flag.checkered").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
            Text(result.placeLine ?? "Done with the group").font(.title2.bold()).foregroundStyle(Theme.textPrimary)
            if let line = result.categoryLine { Text(line).font(.subheadline).foregroundStyle(Theme.textSecondary) }
            HStack(spacing: Theme.Spacing.lg) {
                if let seconds = result.seconds { Text(Format.clock(Int(seconds))).font(.metric) }
                if let gap = result.gapSeconds, gap > 0.5 { Text("+\(Int(gap.rounded())) s").font(.monoCaption) }
                if result.sprintPoints > 0 { Label("\(result.sprintPoints)", systemImage: "bolt.fill").font(.monoCaption) }
                if result.komPoints > 0 { Label("\(result.komPoints)", systemImage: "mountain.2.fill").font(.monoCaption) }
            }
            .foregroundStyle(Theme.textPrimary)
            RivalOutcomeRows(result: result)
            ForEach(result.rows.prefix(5)) { row in EventResultRow(row: row) }
        }
        .padding(Theme.Spacing.md)
        .frame(width: width)
        .frame(maxWidth: width ?? .infinity, alignment: .leading)
        .rideSurface()
    }
}

struct EventResultRow: View {
    let row: EventResult.Row

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Text("\(row.place)").font(.monoCaption).frame(width: 24, alignment: .trailing)
            Text(row.isYou ? "You" : row.name).font(row.isYou ? .caption.weight(.semibold) : .caption).lineLimit(1)
            if let category = row.category { Text(category.rawValue).font(.monoCaption).foregroundStyle(Theme.textSecondary) }
            Spacer()
            Text(row.seconds.map { Format.clock(Int($0)) } ?? "on the road").font(.monoCaption)
        }
        .foregroundStyle(row.isYou ? Theme.accent : Theme.textPrimary)
        .accessibilityElement(children: .combine)
    }
}

/// What an event ride adds to the HUD's right column: the race card, or the field a group ride or workout rides with.
struct RideEventSide: View {
    let ride: ZephyrRideSession

    var body: some View {
        if let event = ride.event, !ride.isInPen {
            if ride.showsFinishCard, let result = ride.eventResult {
                EventFinishCard(result: result)
            } else if let position = ride.racePosition {
                RacePositionCard(position: position, distanceM: event.distanceM, ride: ride)
            }
            if ride.canWatch { WatchRaceButton { ride.watchRace() } }
            if let catchUp = ride.catchUp { CatchUpCard(status: catchUp) { ride.takeBottle() } }
        }
    }
}

extension View {
    /// The pen's countdown in the middle, its last five seconds in big numerals, and a line's points at the top.
    /// `topInset` nil leaves the line's points to the caller, as a stand's HUD puts them in a slot of their own.
    func rideEventOverlays(_ ride: ZephyrRideSession, topInset: CGFloat? = 90) -> some View {
        overlay {
            // The last five seconds count down big instead, with the gun's "GO" in the HUD's moments.
            if let event = ride.event, let seconds = ride.penSeconds, seconds > RaceCountdown.fromSeconds {
                EventPenCard(event: event, seconds: seconds, riders: ride.riderCount, category: ride.category, ride: ride)
            } else if ride.event != nil, let label = RaceCountdown.label(penSeconds: ride.penSeconds) {
                RaceCountdownMoment(label: label)
            }
        }
        .overlay(alignment: .top) {
            if let topInset { RideEventNotices(ride: ride).padding(.top, topInset) }
        }
    }
}

/// A line's points, the fence and the left card, one under the other.
struct RideEventNotices: View {
    let ride: ZephyrRideSession

    var body: some View {
        VStack(spacing: Theme.Spacing.sm) {
            if let line = ride.lineBanner { LineBanner(line: line).transition(.opacity) }
            if let fence = ride.fence { FenceCard(status: fence).transition(.opacity) }
            if ride.showsLeftCard { LeftEventCard().transition(.opacity) }
        }
    }
}

#Preview("Event pen") {
    EventPenCard(event: RideEvent(id: "p", kind: .race, name: "Harbour Crit City", start: .now, routeID: "harbour-crit", laps: 3,
                                  fieldSize: 30, distanceM: 4_500),
                 seconds: 42, riders: 31, category: .c)
        .padding()
        .environment(\.floatsOverWorld, false)
}

#Preview("Event pen, summit finish") {
    EventPenCard(event: RideEvent(id: "s", kind: .race, name: "Summit Showdown", start: .now, routeID: "alpe-dhuez", laps: 1,
                                  fieldSize: 24, finish: .summit, distanceM: 12_600, isSummitFinish: true),
                 seconds: 42, riders: 25, category: .c)
        .padding()
        .environment(\.floatsOverWorld, false)
}

#Preview("Race position") {
    RacePositionCard(position: RacePosition(
        place: 4, fieldSize: 31, gapToLeaderSeconds: 3, metresToGo: 6200,
        groups: [.init(label: .breakaway, riders: 2, gapSeconds: 14, hasYou: false), .init(label: .bunch, riders: 21, gapSeconds: 2, hasYou: true),
                 .init(label: .dropped, riders: 6, gapSeconds: -35, hasYou: false)],
        droppedSeconds: nil, sprintPoints: 8, komPoints: 4, finished: false).withNeighbours, distanceM: 12_600)
        .padding()
        .environment(\.floatsOverWorld, false)
}

#Preview("Line and finish") {
    VStack {
        LineBanner(line: LineResult(key: "1-1", name: "Havenmouth Sprint", kind: .sprint, lap: 2,
                                    top: [.init(name: "Ines Duarte", points: 10, isYou: false), .init(name: "You", points: 8, isYou: true)]))
        EventFinishCard(result: EventResult(eventID: "e", kind: .race, name: "Harbour Crit City", place: 4, fieldSize: 31, category: .c,
                                            categoryPlace: 3, categorySize: 22, seconds: 1460, gapSeconds: 6, sprintPoints: 8,
                                            rows: [.init(place: 1, name: "Ines Duarte", category: .c, seconds: 1454),
                                                   .init(place: 4, name: "You", category: .c, seconds: 1460, isYou: true)]))
    }
    .padding()
    .environment(\.floatsOverWorld, false)
}

extension RacePosition {
    /// The preview's position with riders either side and a time to the line.
    var withNeighbours: RacePosition {
        var position = self
        position.ahead = .init(name: "Ines Duarte", gapSeconds: 1.4)
        position.behind = .init(name: "Kenji Morita", gapSeconds: -0.6)
        position.etaSeconds = 760
        return position
    }
}
