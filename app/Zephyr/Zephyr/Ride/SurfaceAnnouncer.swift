// Ride/SurfaceAnnouncer.swift
// Zephyr
//
// Names the road surface for a few seconds when the rider rolls onto cobbles, gravel, bricks, boards or rough asphalt.

import SwiftUI
import ZephyrKit

struct SurfaceAnnouncer: View {
    let stretch: () -> SurfaceStretch?
    @State private var shown: SurfaceStretch?
    @State private var last: SurfaceStretch?

    static let holdSeconds = 4.0

    var body: some View {
        ZStack {
            if let shown { SurfaceChip(stretch: shown).transition(.move(edge: .top).combined(with: .opacity)) }
        }
        .task {
            var since = Date.distantPast
            while !Task.isCancelled {
                let now = stretch()
                if now != last {
                    last = now
                    let rough = now.flatMap { $0.surface == .asphalt ? nil : $0 }
                    withAnimation { shown = rough }
                    since = .now
                } else if shown != nil, Date.now.timeIntervalSince(since) > Self.holdSeconds {
                    withAnimation { shown = nil }
                }
                try? await Task.sleep(for: .milliseconds(250))
            }
        }
    }
}
