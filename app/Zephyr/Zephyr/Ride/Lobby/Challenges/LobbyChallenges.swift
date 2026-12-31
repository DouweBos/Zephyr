// Ride/Lobby/Challenges/LobbyChallenges.swift
// Zephyr
//
// The lobby's community challenges: the week's distance (or the year's end), Route of the Week and Climb of the Week
// from the server, each with your progress, how many take part, the days left, Join and Ride it.

import SwiftUI
import ZephyrKit

struct LobbyChallenges: View {
    @Environment(AppSession.self) private var app
    @State private var now = Date.now
    @State private var width: CGFloat = 900

    var body: some View {
        let store = app.worldChallenges
        let loading = store.challenges.isEmpty
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Challenges").font(.title3.weight(.semibold)).foregroundStyle(Theme.textPrimary)
            // Side by side, the same height, where three fit; stacked otherwise.
            let layout = width >= 720 ? AnyLayout(HStackLayout(alignment: .top, spacing: Theme.Spacing.md))
                : AnyLayout(VStackLayout(spacing: Theme.Spacing.md))
            layout {
                ForEach(loading ? WorldChallenges.preview.challenges : store.challenges) { challenge in
                    ChallengeCard(challenge: challenge, now: now, offline: store.isOffline, joining: store.joining == challenge.id,
                                  join: { Task { await app.joinChallenge(challenge) } },
                                  ride: challenge.routeID == nil ? nil : { Task { await app.rideChallenge(challenge) } })
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .redacted(reason: loading ? .placeholder : [])
            .disabled(loading)
            .accessibilityHidden(loading)
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .task {
            await app.refreshChallenges()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                now = .now
            }
        }
    }
}

#Preview("Lobby challenges") {
    let app = AppSession.preview()
    app.worldChallenges.show(.loaded(.preview))
    return ScrollView { LobbyChallenges().padding() }
        .environment(app)
        .frame(width: 960, height: 420)
        .background(Theme.background)
}

#Preview("Lobby challenges, offline") {
    let app = AppSession.preview()
    app.worldChallenges.show(.offline(.seeded(at: Int(Date.now.timeIntervalSince1970))))
    return ScrollView { LobbyChallenges().padding() }
        .environment(app)
        .frame(width: 600, height: 760)
        .background(Theme.background)
}
