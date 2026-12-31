// Ride/Lobby/Challenges/TodayChallengesCard.swift
// Zephyr
//
// The week's community challenges on the iPhone's Today, which has no lobby: each with your progress, how many take
// part and the days left, and Join; riding them is the Mac's.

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
        }
        .task { await app.refreshChallenges() }
    }
}

#Preview("Today's challenges") {
    let app = AppSession.preview()
    app.worldChallenges.show(.loaded(.preview))
    return ScrollView { TodayChallengesCard().padding() }
        .environment(app)
        .frame(width: 390, height: 900)
        .background(Theme.background)
}
