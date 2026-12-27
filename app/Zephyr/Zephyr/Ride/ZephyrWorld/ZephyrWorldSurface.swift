// Ride/ZephyrWorld/ZephyrWorldSurface.swift
// Zephyr
//
// Shows Zephyr World's frames in Zephyr's window: the renderer shares the layer it draws into, and a CALayerHost
// (private Core Animation API, as Godot's editor and browsers use it) shows it here, under the ride's HUD.

#if os(macOS)
import AppKit
import SwiftUI

struct ZephyrWorldSurface: NSViewRepresentable {
    let contextID: UInt32
    /// The view's size in points and its scale, whenever either changes, for the renderer to draw at.
    let resized: (CGSize, CGFloat) -> Void

    func makeNSView(context: Context) -> SurfaceView {
        let view = SurfaceView()
        view.resized = resized
        view.show(contextID)
        return view
    }

    func updateNSView(_ view: SurfaceView, context: Context) {
        view.resized = resized
        view.show(contextID)
    }

    final class SurfaceView: NSView {
        var resized: ((CGSize, CGFloat) -> Void)?
        private var host: CALayer?
        private var shownID: UInt32 = 0
        private var reported: (CGSize, CGFloat)?

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        func show(_ id: UInt32) {
            guard id != shownID, let type = NSClassFromString("CALayerHost") as? CALayer.Type else { return }
            host?.removeFromSuperlayer()
            let host = type.init()
            host.setValue(id, forKey: "contextId")
            host.anchorPoint = .zero
            host.frame = bounds
            layer?.addSublayer(host)
            self.host = host
            shownID = id
        }

        // The world takes no clicks: the HUD's controls and the ride screen's keys stay Zephyr's.
        override func hitTest(_ point: NSPoint) -> NSView? { nil }

        // SwiftUI sizes the view by its frame, without a layout pass.
        override func setFrameSize(_ size: NSSize) {
            super.setFrameSize(size)
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            host?.frame = bounds
            CATransaction.commit()
            report()
        }

        override func viewDidChangeBackingProperties() {
            super.viewDidChangeBackingProperties()
            report()
        }

        private func report() {
            let scale = window?.backingScaleFactor ?? 1
            guard bounds.width > 0, reported.map({ $0.0 != bounds.size || $0.1 != scale }) ?? true else { return }
            reported = (bounds.size, scale)
            resized?(bounds.size, scale)
        }
    }
}
#endif
