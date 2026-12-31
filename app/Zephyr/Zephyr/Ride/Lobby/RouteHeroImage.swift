// Ride/Lobby/RouteHeroImage.swift
// Zephyr
//
// A route's hero still: rendered by the ride engine's viewer (`scripts/render-route-heroes.sh`) into
// world/assets/generated/route-heroes/, read where the world's assets are. A route without one shows its profile.

import CoreGraphics
import ImageIO
import SwiftUI
import ZephyrKit

struct RouteHeroImage: View {
    let routeID: String
    /// Drawn while the still loads, or when the route has none.
    var route: Route?
    @State private var image: CGImage?

    var body: some View {
        ZStack {
            Theme.World.sky
            if let image {
                Image(decorative: image, scale: 1).resizable().scaledToFill().transition(.opacity)
            } else if let route {
                ElevationProfileView(route: route, height: 60).opacity(0.5).padding(.top, 40)
            }
        }
        .clipped()
        .accessibilityHidden(true)
        .task(id: routeID) {
            if let cached = RouteHeroes.cache[routeID] { image = cached; return }
            let id = routeID, url = RouteHeroes.url(id)
            let loaded = await Task.detached(priority: .utility) { RouteHeroes.load(url) }.value
            RouteHeroes.cache[id] = loaded
            withAnimation(.easeOut(duration: 0.25)) { image = loaded }
        }
    }
}

enum RouteHeroes {
    @MainActor static var cache: [String: CGImage] = [:]

    /// The still free rides show: the island's market town.
    static let roamID = "polder-loop"

    @MainActor static func url(_ routeID: String) -> URL? {
        RustWorld.assetsDirectory?.appendingPathComponent("generated/route-heroes/\(routeID).jpg")
    }

    nonisolated static func load(_ url: URL?) -> CGImage? {
        guard let url, let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return CGImageSourceCreateImageAtIndex(source, 0, nil)
    }
}

#Preview("Route hero") {
    RouteHeroImage(routeID: "polder-loop", route: EngineRoutes.route(id: "polder-loop"))
        .frame(width: 320, height: 180)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.card))
        .padding()
        .background(Theme.background)
}
