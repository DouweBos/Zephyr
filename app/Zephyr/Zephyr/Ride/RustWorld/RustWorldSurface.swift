// Ride/RustWorld/RustWorldSurface.swift
// Zephyr
//
// The Metal layer the ride engine draws into, in Zephyr's window under the ride's HUD.

#if os(macOS)
import AppKit
import QuartzCore
import SwiftUI

final class RustWorldLayerView: NSView {
    let metalLayer = CAMetalLayer()
    /// The drawable's new size in pixels.
    var resized: ((UInt32, UInt32) -> Void)?

    convenience init() { self.init(frame: .zero) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        metalLayer.pixelFormat = .bgra8Unorm_srgb
        metalLayer.framebufferOnly = true
        metalLayer.isOpaque = true
        layer = metalLayer
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func makeBackingLayer() -> CALayer { metalLayer }

    var pixelSize: (UInt32, UInt32) {
        let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        let size = bounds.size == .zero ? CGSize(width: 1280, height: 720) : bounds.size
        return (UInt32(max(1, size.width * scale)), UInt32(max(1, size.height * scale)))
    }

    // The world takes no clicks: the HUD's controls and the ride screen's keys stay Zephyr's.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        metalLayer.contentsScale = window?.backingScaleFactor ?? 2
        report()
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        report()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        metalLayer.contentsScale = window?.backingScaleFactor ?? 2
        report()
    }

    private func report() {
        let (width, height) = pixelSize
        metalLayer.drawableSize = CGSize(width: Double(width), height: Double(height))
        resized?(width, height)
    }
}

struct RustWorldSurface: NSViewRepresentable {
    let view: RustWorldLayerView

    func makeNSView(context: Context) -> RustWorldLayerView { view }
    func updateNSView(_ view: RustWorldLayerView, context: Context) {}
}
#endif
