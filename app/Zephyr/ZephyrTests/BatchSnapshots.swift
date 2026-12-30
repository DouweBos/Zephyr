import AppKit
import SwiftUI
import Testing
@testable import Zephyr

/// Renders onboarding, riders, calendar and connections views to `build/snapshots/onboarding/`.
@MainActor
enum BatchSnapshots {
    static func render(_ view: some View, name: String, size: CGSize, scheme: ColorScheme = .light) throws {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).background(Theme.background)
            .environment(\.colorScheme, scheme))
        host.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now.addingTimeInterval(0.4))
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try SnapshotWriter.save(try #require(bitmap.cgImage), name: name, in: "onboarding")
    }
}
