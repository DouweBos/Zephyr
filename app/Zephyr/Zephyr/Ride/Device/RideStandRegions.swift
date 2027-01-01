// Ride/Device/RideStandRegions.swift
// Zephyr
//
// Where each part of a stand's HUD goes, so the middle of the world stays clear: the numbers along the top, the workout
// down the left, the group down the right, and the profile, controls and map along the bottom edge.

import CoreGraphics

struct RideStandRegions: Equatable {
    var strip: CGRect
    /// The workout, then an event's card and a segment under it.
    var left: CGRect
    /// The ride's announcements and an event's line, between the columns when there's room; nil puts them in `left`.
    var notices: CGRect?
    var right: CGRect
    /// Nil when the window is too narrow for it beside the controls.
    var profile: CGRect?
    var controls: CGRect
    var minimap: CGRect

    static let margin: CGFloat = 16
    static let stripHeight: CGFloat = 140
    static let rightWidth: CGFloat = 320
    static let minimapSide: CGFloat = 256
    static let profileHeight: CGFloat = 170
    static let controlsHeight: CGFloat = 80
    /// The touch bar's compact row, its five 64 pt buttons and their padding.
    static let controlsMinWidth: CGFloat = 400
    static let noticesMinWidth: CGFloat = 280
    static let noticesMaxHeight: CGFloat = 220

    static func profileWidth(for width: CGFloat) -> CGFloat { min(440, max(300, (width * 0.3).rounded())) }

    init(in size: CGSize) {
        let margin = Self.margin, width = size.width, height = size.height
        strip = CGRect(x: margin, y: margin, width: width - 2 * margin, height: Self.stripHeight)
        let top = strip.maxY + margin
        minimap = CGRect(x: width - margin - Self.minimapSide, y: height - margin - Self.minimapSide,
                         width: Self.minimapSide, height: Self.minimapSide)

        let profileWidth = Self.profileWidth(for: width)
        let gapBesideProfile = minimap.minX - margin - (margin + profileWidth + margin)
        profile = gapBesideProfile >= Self.controlsMinWidth
            ? CGRect(x: margin, y: height - margin - Self.profileHeight, width: profileWidth, height: Self.profileHeight) : nil
        let controlsX = profile.map { $0.maxX + margin } ?? margin
        controls = CGRect(x: controlsX, y: height - margin - Self.controlsHeight,
                          width: minimap.minX - margin - controlsX, height: Self.controlsHeight)

        let leftBottom = (profile?.minY ?? controls.minY) - margin
        left = CGRect(x: margin, y: top, width: RideWorkoutBar.columnWidth, height: max(0, leftBottom - top))
        right = CGRect(x: width - margin - Self.rightWidth, y: top, width: Self.rightWidth, height: max(0, minimap.minY - margin - top))
        let noticesX = left.maxX + margin, noticesWidth = right.minX - margin - noticesX
        notices = noticesWidth >= Self.noticesMinWidth
            ? CGRect(x: noticesX, y: top, width: noticesWidth, height: min(Self.noticesMaxHeight, right.height)) : nil
    }

    var all: [CGRect] { [strip, left, right, controls, minimap] + [notices, profile].compactMap(\.self) }
}
