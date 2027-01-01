// Ride/Device/RideDeviceLayout.swift
// Zephyr
//
// Which ride screen a device gets: the Mac's, an iPad on a stand (the world full screen), an iPad upright (the world
// over the numbers), or an iPhone in a holder (numbers first, a smaller world), and where the world and panels sit.

import CoreGraphics

enum RideDeviceKind: Equatable {
    case mac, pad, phone

    @MainActor static var current: RideDeviceKind {
        #if os(macOS)
        .mac
        #else
        DeviceIdiom.isPad ? .pad : .phone
        #endif
    }
}

enum RideDeviceLayout: Equatable {
    /// The Mac's ride screen: the world fills the window, the HUD floats over it.
    case mac
    /// An iPad wider than tall, on a stand: the world full screen, the HUD round its edges (RideStandHUD).
    case stand
    /// An iPad taller than wide: the world on top, the numbers and workout below.
    case padPortrait
    /// An iPhone upright in a holder, or an iPad window as narrow as one: numbers first, a smaller world.
    case holder
    /// An iPhone on its side: the world left, the numbers right.
    case holderLandscape

    /// A window narrower than this on an iPad (Slide Over, a third of Split View) rides as a phone does.
    static let padCompactWidth: CGFloat = 700
    /// A wide iPad window shorter than this (Stage Manager) has no room for the stand's columns: it rides as a phone on its side.
    static let standMinHeight: CGFloat = 720

    static func resolve(device: RideDeviceKind, size: CGSize) -> RideDeviceLayout {
        switch device {
        case .mac: .mac
        case .pad where size.width < padCompactWidth: .holder
        case .pad where size.width <= size.height: .padPortrait
        case .pad: size.height >= standMinHeight ? .stand : .holderLandscape
        case .phone: size.width > size.height ? .holderLandscape : .holder
        }
    }

    /// The world over the whole screen with the HUD floating on it, as on the Mac.
    var floatsHUD: Bool { self == .mac || self == .stand }

    /// Where the world and the panels go in `size`: the world (nil for Numbers only, or none over the whole screen),
    /// the numbers and workout above the touch bar, and the touch bar.
    static let portraitPanel: CGFloat = 600

    func frames(in size: CGSize, showsWorld: Bool) -> RideFrames {
        let full = CGRect(origin: .zero, size: size)
        if floatsHUD, showsWorld { return RideFrames(world: full, panel: nil, bar: nil) }
        let bar: CGFloat = self == .holder || self == .holderLandscape ? 104 : 120
        if self == .holderLandscape, showsWorld {
            let split = (size.width * 0.55).rounded()
            let column = CGRect(x: split, y: 0, width: size.width - split, height: size.height)
            return RideFrames(world: CGRect(x: 0, y: 0, width: split, height: size.height),
                              panel: CGRect(x: column.minX, y: 0, width: column.width, height: column.height - bar),
                              bar: CGRect(x: column.minX, y: column.height - bar, width: column.width, height: bar))
        }
        let barRect = CGRect(x: 0, y: size.height - bar, width: size.width, height: bar)
        guard showsWorld else {
            return RideFrames(world: nil, panel: CGRect(x: 0, y: 0, width: size.width, height: size.height - bar), bar: barRect)
        }
        switch self {
        case .padPortrait:
            // The panel keeps room for the numbers, workout, profile and minimap without scrolling; the world the rest.
            let world = min(size.height * 0.5, max(size.height * 0.4, size.height - bar - Self.portraitPanel)).rounded()
            return RideFrames(world: CGRect(x: 0, y: 0, width: size.width, height: world),
                              panel: CGRect(x: 0, y: world, width: size.width, height: size.height - world - bar), bar: barRect)
        default:
            // The holder: the numbers and workout on top, the world under them, the bar at the foot.
            let panel = (size.height * 0.5).rounded()
            return RideFrames(panel: CGRect(x: 0, y: 0, width: size.width, height: panel),
                              world: CGRect(x: 0, y: panel, width: size.width, height: size.height - panel - bar), bar: barRect)
        }
    }
}

struct RideFrames: Equatable {
    var world: CGRect?
    var panel: CGRect?
    var bar: CGRect?

    init(world: CGRect?, panel: CGRect?, bar: CGRect?) {
        self.world = world
        self.panel = panel
        self.bar = bar
    }

    init(panel: CGRect, world: CGRect, bar: CGRect) {
        self.init(world: world, panel: panel, bar: bar)
    }
}
