// Ride/Summary/RideSummaryHero.swift
// Zephyr
//
// The top of the Mac's summary: a still from the ride (the finish, else the latest) across the card, with whether it
// was saved, the route and the day over its foot. Until a still is written, the route's hero still or the sky.

import CoreGraphics
import SwiftUI
import ZephyrKit

struct RideSummaryHero: View {
    let still: RideStill?
    let routeID: String
    let title: String
    let subtitle: String
    /// Still waiting for the finish still, so a spinner shows over the stand-in.
    var developing = false
    @State private var image: CGImage?

    var body: some View {
        // The still fills a fixed frame as an overlay, so its overflow never moves the title off the bottom.
        Color.clear
            .frame(height: 300)
            .frame(maxWidth: .infinity)
            .overlay {
                if let image {
                    Image(decorative: image, scale: 1).resizable().scaledToFill().transition(.opacity)
                } else {
                    RouteHeroImage(routeID: routeID)
                }
            }
            .overlay {
                LinearGradient(colors: [.clear, Theme.World.vignette.opacity(0.85)], startPoint: .center, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(.largeTitle, design: .rounded, weight: .bold)).foregroundStyle(Theme.World.signWhite)
                    Text(subtitle).font(.subheadline.weight(.medium)).foregroundStyle(Theme.World.signWhite.opacity(0.85))
                }
                .padding(Theme.Spacing.xl)
            }
            .overlay(alignment: .topTrailing) {
                if developing, image == nil {
                    ProgressView()
                        .controlSize(.small)
                        .padding(Theme.Spacing.sm)
                        .background(Theme.surface.opacity(0.8), in: Circle())
                        .padding(Theme.Spacing.lg)
                        .accessibilityLabel("Developing the finish still")
                }
            }
            .clipped()
            .accessibilityElement(children: .combine)
            .task(id: still?.file) {
                guard let file = still?.file else { return }
                let loaded = await Task.detached(priority: .userInitiated) { RideGallery.image(at: file) }.value
                withAnimation(.easeOut(duration: 0.4)) { image = loaded }
            }
    }
}

#Preview("Ride summary hero") {
    RideSummaryHero(still: nil, routeID: "polder-loop", title: "Ride saved", subtitle: "Polder Loop · Thursday 31 December",
                    developing: true)
        .frame(width: 880)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.glass))
        .padding()
        .background(Theme.World.sky)
}
