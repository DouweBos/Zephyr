// Ride/Remote/CompanionEventCard.swift
// Zephyr
//
// An event on the companion, as the Mac's HUD has it: the pen's countdown, then the race card with a sprint or KOM
// line's points over it, and your finish once you're over the line; a group ride's fence and sticky bottle; rivals
// picked from the phone; after your line, who the Mac is watching and the results coming in.

import SwiftUI
import ZephyrKit

struct CompanionEventCard: View {
    let event: RideRemoteStatus.EventStatus
    @Environment(\.companionHost) private var host
    /// Sends the sticky bottle or a rival to the Mac.
    var send: (RideRemoteCommand) -> Void = { _ in }

    var body: some View {
        VStack(spacing: Theme.Spacing.md) {
            if let seconds = event.penSeconds, seconds > 0 {
                pen(seconds)
                if let picks = event.rivalPicks { CompanionRivalsButton(picks: picks, send: send) }
            } else {
                if let line = event.line { LineBanner(line: line).frame(maxWidth: .infinity) }
                if let fence = event.fence { FenceCard(status: fence).frame(maxWidth: .infinity) }
                if event.leftEvent == true { LeftEventCard().frame(maxWidth: .infinity) }
                if let catchUp = event.catchUp { CatchUpCard(status: catchUp, take: { send(.stickyBottle) }, width: nil) }
                if let watching = event.watching {
                    RaceWatchCompanionCard(status: watching)
                } else if let finish = event.finish {
                    EventFinishCard(result: finish, width: nil)
                } else if let position = event.position {
                    RacePositionCard(position: position, distanceM: event.distanceM, width: nil)
                    if let picks = event.rivalPicks { CompanionRivalsButton(picks: picks, send: send) }
                }
            }
        }
        .environment(\.floatsOverWorld, false)
    }

    private func pen(_ seconds: Double) -> some View {
        VStack(spacing: Theme.Spacing.xs) {
            Label(event.kind == .race ? "In the pen" : "Waiting to start", systemImage: event.kind.symbol)
                .font(.sectionLabel)
                .foregroundStyle(Theme.textSecondary)
            Text(event.name).font(.headline).foregroundStyle(Theme.textPrimary)
            Text(Format.clock(Int(seconds.rounded(.up)))).font(.metricHero).foregroundStyle(Theme.accent)
                .accessibilityLabel("Starts in \(Int(seconds.rounded(.up))) seconds")
            Text("\(Format.km(event.distanceM)) · warm up on the \(host)'s trainer").font(.monoCaption).foregroundStyle(Theme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .card()
    }
}

/// "Pick rivals" on the phone: the Mac's picker in a sheet, each pick sent back to the Mac.
struct CompanionRivalsButton: View {
    let picks: RivalPicks
    let send: (RideRemoteCommand) -> Void
    @State private var picking = false

    var body: some View {
        Button { picking = true } label: {
            Label(picks.rivals.isEmpty ? "Pick rivals" : "Rivals · \(picks.rivals.count)", systemImage: "star.circle")
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
        .sheet(isPresented: $picking) {
            ScrollView { RivalPicker(picks: picks) { send(.rival($0)) }.frame(maxWidth: .infinity) }
                .presentationDetents([.medium, .large])
        }
    }
}

extension RideRemoteStatus.EventStatus {
    /// Harbour Crit City on its second lap: fourth in the bunch, just after the sprint.
    static let preview = RideRemoteStatus.EventStatus(
        name: "Harbour Crit City", kind: .race, distanceM: 12_600,
        position: RacePosition(place: 4, fieldSize: 31, gapToLeaderSeconds: 3, metresToGo: 6_200,
                               groups: [.init(label: .breakaway, riders: 2, gapSeconds: 14, hasYou: false),
                                        .init(label: .bunch, riders: 21, gapSeconds: 2, hasYou: true),
                                        .init(label: .dropped, riders: 6, gapSeconds: -35, hasYou: false)],
                               droppedSeconds: nil, sprintPoints: 8, komPoints: 0, finished: false).withNeighbours,
        line: LineResult(key: "1-2", name: "Havenmouth Sprint", kind: .sprint, lap: 2,
                         top: [.init(name: "Ines Duarte", points: 10, isYou: false), .init(name: "You", points: 8, isYou: true)]))

    /// A group ride: off the back with the bottle on offer, then past the fence up the road.
    static let groupRidePreview: RideRemoteStatus.EventStatus = {
        var event = RideRemoteStatus.EventStatus(name: "Coastal Coffee Ride", kind: .groupRide, distanceM: 30_000)
        event.catchUp = CatchUpStatus(metresToGroup: 64, readyInSeconds: 0, isTowing: false)
        event.fence = FenceStatus(aheadSeconds: 7, pastFenceM: 18, secondsLeft: 21)
        return event
    }()

    /// After your line, the Mac watching the leader in.
    static let watchingPreview: RideRemoteStatus.EventStatus = {
        var event = RideRemoteStatus.EventStatus(name: "Harbour Crit City", kind: .race, distanceM: 12_600)
        event.watching = .preview
        return event
    }()

    static let resultPreview = EventResult(
        eventID: "e", kind: .race, name: "Harbour Crit City", place: 4, fieldSize: 31, category: .c, categoryPlace: 3, categorySize: 22,
        seconds: 1_460, gapSeconds: 6, sprintPoints: 8,
        rows: [.init(place: 1, name: "Ines Duarte", category: .c, seconds: 1_454), .init(place: 2, name: "Mo Baker", category: .b, seconds: 1_455),
               .init(place: 4, name: "You", category: .c, seconds: 1_460, sprintPoints: 8, isYou: true)])
}

#Preview("Companion race") {
    ScrollView {
        VStack(spacing: Theme.Spacing.lg) {
            CompanionEventCard(event: .preview)
            CompanionEventCard(event: .init(name: "Summit Showdown", kind: .race, distanceM: 13_800, penSeconds: 42))
            CompanionEventCard(event: .groupRidePreview)
            CompanionEventCard(event: .watchingPreview)
            CompanionEventCard(event: .init(name: "Harbour Crit City", kind: .race, distanceM: 12_600,
                                            finish: RideRemoteStatus.EventStatus.resultPreview))
        }
        .padding()
    }
    .background(Theme.background)
}
