import AppKit
import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// Renders "Who's riding?" and the sidebar's rider switcher to `build/snapshots/riders/`.
@MainActor @Suite(.serialized)
struct RiderSnapshotTests {
    private static func render(_ view: some View, name: String, size: CGSize, scheme: ColorScheme = .light) throws {
        let host = NSHostingView(rootView: view.environment(\.colorScheme, scheme))
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now.addingTimeInterval(0.5))
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try SnapshotWriter.save(try #require(bitmap.cgImage), name: name, in: "riders")
    }

    @Test func thePickerAndSwitcherRender() throws {
        let riders = Riders.mock(device: .mock(signedIn: true, riders: 3), requested: nil)
        #expect(riders.showsPicker)
        try Self.render(RiderPickerView(choices: RiderChoice.previews, choose: { _, _ in }, add: {}), name: "picker",
                        size: CGSize(width: 900, height: 560))
        try Self.render(RiderPickerView(choices: RiderChoice.previews, choose: { _, _ in }, add: {}), name: "picker-dark",
                        size: CGSize(width: 900, height: 560), scheme: .dark)
        try Self.render(RiderSwitcher(active: riders.active, choices: riders.choices, isRiding: false, switchTo: { _ in },
                                      add: {}, showPicker: {}).padding().background(Theme.background),
                        name: "switcher", size: CGSize(width: 240, height: 64))
    }
}
