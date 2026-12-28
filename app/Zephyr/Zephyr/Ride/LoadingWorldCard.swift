// Ride/LoadingWorldCard.swift
// Zephyr
//
// What a ride shows while its world loads: how far Aeolia has got, and a start that waits for it.

import SwiftUI

struct LoadingWorldCard: View {
    let load: WorldLoad
    let title: String
    let startsWhenReady: Bool
    /// An event's pen, its countdown held until the road is in.
    var penSeconds: Double?
    let start: () -> Void
    let close: () -> Void

    private var stage: String {
        switch load {
        case .starting: "Starting Zephyr World"
        case .building: "Building the island round you"
        case .ready: "Ready"
        }
    }

    /// The whole percent the label reads; the bar fills to exactly this, so the two never disagree.
    var percent: Int? {
        if case let .building(value) = load { return Int((min(max(value, 0), 1) * 100).rounded(.down)) }
        return nil
    }

    private var note: String {
        if let penSeconds, penSeconds > 0 {
            let clock = Format.clock(Int(penSeconds.rounded(.up)))
            return "The pen's countdown (\(clock)) waits for the road, so the race never starts before it's drawn."
        }
        return startsWhenReady ? "Your ride starts as soon as the road is in."
            : "The clock starts when you do: press Start or start pedalling once the road is in."
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                Text("Loading Aeolia").font(.title2.bold()).foregroundStyle(Theme.textPrimary)
                Text(title).font(.rowTitle).foregroundStyle(Theme.textSecondary)
            }
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
                if let percent {
                    LoadBar(fraction: Double(percent) / 100)
                } else {
                    ProgressView().progressViewStyle(.linear).tint(Theme.accent)
                }
                HStack {
                    Text(stage).font(.caption).foregroundStyle(Theme.textSecondary)
                    Spacer()
                    if let percent { Text("\(percent)%").font(.monoCaption).foregroundStyle(Theme.textSecondary) }
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(stage), \(percent ?? 0) percent")
            Text(note)
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: Theme.Spacing.md) {
                if penSeconds == nil {
                    Button(action: start) {
                        Label(startsWhenReady ? "Starting when ready" : "Start when ready", systemImage: "play.fill")
                            .padding(.horizontal, Theme.Spacing.sm)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(startsWhenReady)
                }
                Spacer()
                GlassIconButton(symbol: "xmark", label: "Close", action: close)
            }
        }
        .padding(Theme.Spacing.xl)
        .frame(maxWidth: 420)
        .glass(in: RoundedRectangle(cornerRadius: Theme.Radius.glass))
    }
}

/// The card's determinate bar, drawn rather than AppKit's, whose animated fill lags the value it's given.
struct LoadBar: View {
    let fraction: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.textSecondary.opacity(0.25))
                Capsule().fill(Theme.accent).frame(width: proxy.size.width * min(max(fraction, 0), 1))
            }
        }
        .frame(height: 4)
        .accessibilityHidden(true)
    }
}

#Preview("Loading Aeolia, building") {
    LoadingWorldCard(load: .building(0.72), title: "Col du Vent", startsWhenReady: false, start: {}, close: {})
        .padding(40)
        .background(Theme.World.cover)
}

#Preview("Loading Aeolia, pen held") {
    LoadingWorldCard(load: .building(0.4), title: "Harbour Crit City", startsWhenReady: false, penSeconds: 20, start: {}, close: {})
        .padding(40)
        .background(Theme.World.cover)
}

#Preview("Loading Aeolia, starting when ready") {
    LoadingWorldCard(load: .starting, title: "Free ride", startsWhenReady: true, start: {}, close: {})
        .padding(40)
        .background(Theme.World.cover)
}
