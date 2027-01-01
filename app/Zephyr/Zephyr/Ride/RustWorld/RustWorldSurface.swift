// Ride/RustWorld/RustWorldSurface.swift
// Zephyr
//
// The Metal layer the ride engine draws into: in Zephyr's window under the ride's HUD on the Mac, and the Garage's stage
// on both platforms.

import QuartzCore
import SwiftUI
#if os(macOS)
import AppKit

final class RustWorldLayerView: NSView {
    let metalLayer = CAMetalLayer()
    /// The drawable's new size in pixels.
    var resized: ((UInt32, UInt32) -> Void)?

    convenience init() { self.init(frame: .zero) }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        Self.configure(metalLayer)
        layer = metalLayer
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func makeBackingLayer() -> CALayer { metalLayer }

    private var scale: CGFloat { window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2 }

    // The world takes no clicks: the HUD's controls and the ride screen's keys stay Zephyr's.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        report()
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        report()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        report()
    }
}

struct RustWorldSurface: NSViewRepresentable {
    let view: RustWorldLayerView

    func makeNSView(context: Context) -> RustWorldLayerView { view }
    func updateNSView(_ view: RustWorldLayerView, context: Context) {}
}
#else
import UIKit

final class RustWorldLayerView: UIView {
    /// A sublayer rather than the view's own: the engine configures it off the main thread as it opens, which UIKit
    /// forbids for a view's backing layer.
    let metalLayer = CAMetalLayer()
    /// The drawable's new size in pixels.
    var resized: ((UInt32, UInt32) -> Void)?

    convenience init() { self.init(frame: .zero) }

    override init(frame: CGRect) {
        super.init(frame: frame)
        Self.configure(metalLayer)
        layer.addSublayer(metalLayer)
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    private var scale: CGFloat { window?.screen.scale ?? traitCollection.displayScale }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        report()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        metalLayer.frame = bounds
        CATransaction.commit()
        report()
    }
}

struct RustWorldSurface: UIViewRepresentable {
    let view: RustWorldLayerView

    func makeUIView(context: Context) -> RustWorldLayerView { view }
    func updateUIView(_ view: RustWorldLayerView, context: Context) {}
}
#endif

extension RustWorldLayerView {
    fileprivate static func configure(_ layer: CAMetalLayer) {
        layer.pixelFormat = .bgra8Unorm_srgb
        layer.framebufferOnly = true
        layer.isOpaque = true
    }

    var pixelSize: (UInt32, UInt32) {
        let size = bounds.size == .zero ? CGSize(width: 1280, height: 720) : bounds.size
        return (UInt32(max(1, size.width * scale)), UInt32(max(1, size.height * scale)))
    }

    fileprivate func report() {
        metalLayer.contentsScale = scale
        let (width, height) = pixelSize
        metalLayer.drawableSize = CGSize(width: Double(width), height: Double(height))
        resized?(width, height)
    }
}
