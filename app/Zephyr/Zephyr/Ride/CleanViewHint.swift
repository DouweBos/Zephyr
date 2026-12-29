// Ride/CleanViewHint.swift
// Zephyr
//
// What the clean view leaves over the world: for a few seconds after H, how to bring the panels back; then nothing.

import SwiftUI

struct CleanViewHint: View {
    /// When the clean view came on.
    let since: Date?
    static let seconds = 3.0
    @State private var shows = true

    var body: some View {
        VStack {
            if shows {
                Label("Clean view. Press H or Esc to bring the panels back.", systemImage: "eye.slash")
                    .font(.callout)
                    .foregroundStyle(Theme.textPrimary)
                    .padding(.horizontal, Theme.Spacing.md)
                    .padding(.vertical, Theme.Spacing.sm)
                    .glass(in: Capsule())
                    .transition(.opacity)
            }
            Spacer()
        }
        .padding(Theme.Spacing.lg)
        .allowsHitTesting(false)
        .task(id: since) {
            shows = true
            try? await Task.sleep(for: .seconds(Self.seconds))
            withAnimation { shows = false }
        }
    }
}

#Preview("Clean view hint") {
    CleanViewHint(since: .now)
        .frame(width: 960, height: 300)
        .background(Theme.World.sky)
}
