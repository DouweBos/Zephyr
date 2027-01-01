// Ride/Lobby/Challenges/TodayChallengesCard.swift
// Zephyr
//
// The week's community challenges on the iPhone's Today, which has no lobby: each with your progress, how many take
// part and the days left, and Join; riding them is the Mac's. Under them Summit Isle's classic climbs from the server.

import SwiftUI
import ZephyrKit

struct TodayChallengesCard: View {
    @Environment(AppSession.self) private var app

    var body: some View {
        let store = app.worldChallenges
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Label("Zephyr Ride challenges", systemImage: "trophy.fill").font(.sectionLabel).foregroundStyle(Theme.textSecondary)
            ForEach(store.challenges) { challenge in
                ChallengeCard(challenge: challenge, now: .now, offline: store.isOffline, joining: store.joining == challenge.id,
                              join: { Task { await app.joinChallenge(challenge) } })
            }
            if store.challenges.contains(where: { $0.routeID != nil }) {
                Text("Ride the Route and Climb of the Week on your Mac in Zephyr Ride.").font(.caption).foregroundStyle(Theme.textSecondary)
            }
            if !app.worldClimbs.climbs.isEmpty {
                Label("Classic climbs on Summit Isle", systemImage: RouteStyle.classic.symbol)
                    .font(.sectionLabel)
                    .foregroundStyle(Theme.textSecondary)
                    .padding(.top, Theme.Spacing.xs)
                ForEach(app.worldClimbs.climbs) { climb in
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading) {
                            Text(climb.name).font(.rowTitle).foregroundStyle(Theme.textPrimary)
                            Text("\(climb.side), \(climb.country)").font(.caption).foregroundStyle(Theme.textSecondary)
                        }
                        Spacer()
                        Text(String(format: "%.1f km · %d m · %.1f%%", climb.lengthKm, Int(climb.gainM), climb.averagePct))
                            .font(.monoCaption)
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .task { await app.refreshChallenges() }
        .task { await app.refreshClimbs() }
    }
}

#Preview("Today's challenges") {
    let app = AppSession.preview()
    app.worldChallenges.show(.loaded(.preview))
    app.worldClimbs.show([.preview])
    return ScrollView { TodayChallengesCard().padding() }
        .environment(app)
        .frame(width: 390, height: 900)
        .background(Theme.background)
}
