// Ride/Device/RideStandHUD.swift
// Zephyr
//
// The HUD over the world on an iPad on a stand: every card in a region of its own round the edges (RideStandRegions),
// sized to read from the saddle, so nothing overlaps and the road in the middle stays clear.

import SwiftUI
import ZephyrKit

struct RideStandHUD<Controls: View>: View {
    let ride: ZephyrRideSession
    @ViewBuilder let controls: Controls

    var body: some View {
        GeometryReader { proxy in
            let regions = RideStandRegions(in: proxy.size)
            ZStack(alignment: .topLeading) {
                place(strip(width: regions.strip.width), in: regions.strip, alignment: .top)
                place(left(regions), in: regions.left, alignment: .topLeading)
                if let notices = regions.notices { place(self.notices, in: notices, alignment: .top) }
                place(group(height: regions.right.height), in: regions.right, alignment: .topTrailing)
                if let profile = regions.profile {
                    place(RideProfileCard(ride: ride, height: 72, showsGraph: .constant(false), offersGraph: false)
                        .frame(width: profile.width).hudCard("profile"), in: profile, alignment: .bottomLeading)
                }
                place(bottomCentre, in: regions.controls, alignment: .bottom)
                place(RideMinimapCard(ride: ride).hudCard("minimap"), in: regions.minimap, alignment: .bottomTrailing)
            }
        }
        .rideEventOverlays(ride, topInset: nil)
    }

    private func place(_ content: some View, in rect: CGRect, alignment: Alignment) -> some View {
        content.frame(width: rect.width, height: rect.height, alignment: alignment).offset(x: rect.minX, y: rect.minY)
    }

    /// The biggest strip that fits: the stand's size with time and distance, then without, then the Mac's size.
    private func strip(width: CGFloat) -> some View {
        let numbers = RideStripNumbers(ride: ride, showsAverages: false)
        return ViewThatFits(in: .horizontal) {
            RideTopStrip(numbers: numbers, large: true)
            RideTopStrip(numbers: numbers, large: true, showsTotals: false)
            RideTopStrip(numbers: numbers, showsTotals: false, tight: true)
        }
        .hudCard("strip")
    }

    /// The workout first; an event's card, a segment and the surface under it while they fit.
    private func left(_ regions: RideStandRegions) -> some View {
        ViewThatFits(in: .vertical) {
            leftColumn(regions, extras: true)
            leftColumn(regions, extras: false)
        }
    }

    private func leftColumn(_ regions: RideStandRegions, extras: Bool) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            if regions.notices == nil { notices }
            RideWorkoutSection(ride: ride, barStyle: .column).hudCard("workout")
            RideEventSide(ride: ride).hudCard("event")
            if extras {
                if let live = ride.liveSegment {
                    SegmentLiveCard(live: live, ghost: ride.ghostDelta(live), compact: true).hudCard("segment")
                }
                SurfaceAnnouncer { ride.stretch }
            }
        }
        .frame(width: RideWorkoutBar.columnWidth, alignment: .leading)
    }

    private var notices: some View {
        VStack(spacing: Theme.Spacing.sm) {
            RideAnnouncementSlot(ride: ride)
            RideMomentsSlot(ride: ride)
            RideEventNotices(ride: ride)
        }
        .hudCard("notices")
    }

    /// The riders round you, as many as the column holds with you among them.
    @ViewBuilder private func group(height: CGFloat) -> some View {
        if !ride.standings.isEmpty {
            RiderListCard(standings: Self.window(ride.standings, rows: Self.rows(in: height)), draft: ride.draft,
                          draftWatts: ride.draftWatts, pacerGroup: ride.pacerGroup, ridingOnAeolia: ride.ridingOnAeolia,
                          kits: ride.kitColours, thumbsUp: ride.canGiveThumbsUp ? { ride.thumbsUp(to: $0) } : nil)
                .hudCard("group")
        }
    }

    private var bottomCentre: some View {
        VStack(spacing: Theme.Spacing.sm) {
            if let cards = ride.shownTurnCards { TurnCards(choice: cards) { ride.setTurn($0) } }
            controls.hudCard("controls")
        }
    }

    /// The list's header and pacer line take about two rows.
    static func rows(in height: CGFloat) -> Int { max(1, Int((height - 96) / 30)) }

    /// `rows` riders with you in the middle where the list allows.
    static func window(_ standings: [GroupStanding], rows: Int) -> [GroupStanding] {
        guard standings.count > rows else { return standings }
        let you = standings.firstIndex { $0.isYou } ?? 0
        let start = min(max(0, you - rows / 2), standings.count - rows)
        return Array(standings[start..<start + rows])
    }
}
