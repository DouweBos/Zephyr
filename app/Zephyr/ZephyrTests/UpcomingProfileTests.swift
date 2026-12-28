import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// The ride HUD's profile of the road ahead (spec/composites/zephyr-ride.md, Riding).
@MainActor
struct UpcomingProfileTests {
    @Test func showsALittleBehindAndTheNextThreeKilometres() throws {
        let route = try #require(RouteLibrary.route(id: "alpe-dhuez"))
        let window = UpcomingProfileView.window(at: 5000, route: route)
        #expect(window.lowerBound == 4700 && window.upperBound == 8000)
        // Never before a point-to-point route's start; a loop's runs back onto the end of the last lap.
        let start = UpcomingProfileView.window(at: 100, route: route).lowerBound
        #expect(start == (route.isLoop ? -200 : 0))
    }

    @Test func aClimbFillsTheProfileAndAFlatRoadStaysFlat() throws {
        // Up Alpe d'Huez's hairpins the next 3 km rise far more than the least span, so the climb fills the card.
        let alpe = try #require(RouteLibrary.route(id: "alpe-dhuez"))
        let steepest = try #require(stride(from: 0, to: alpe.lengthM - 3300, by: 500).map { at in
            stride(from: at, through: at + 3300, by: UpcomingProfileView.stepM).map { alpe.elevation(at: $0) }
        }.max { ($0.max()! - $0.min()!) < ($1.max()! - $1.min()!) })
        let climb = steepest
        let rise = (climb.max() ?? 0) - (climb.min() ?? 0)
        #expect(rise > 150)
        #expect(UpcomingProfileView.verticalSpan(climb) < rise * 1.2)
        // A few metres of ripple on the polder spans the least height, not the whole card.
        #expect(UpcomingProfileView.verticalSpan([0, 2, 1, 3, 0]) == UpcomingProfileView.minimumSpanM)
    }

    @Test func colourByGradientAsZwiftDoes() {
        #expect(UpcomingProfileView.band(forGrade: -0.04) == 2)
        #expect(UpcomingProfileView.band(forGrade: 0.01) == 3)
        #expect(UpcomingProfileView.band(forGrade: 0.045) == 4)
        #expect(UpcomingProfileView.band(forGrade: 0.08) == 5)
        #expect(UpcomingProfileView.band(forGrade: 0.105) == 6)
        #expect(UpcomingProfileView.band(forGrade: 0.15) == 7)
        // Over 100 m, so one noisy sample doesn't flicker.
        #expect(abs(UpcomingProfileView.grade([0, 2.5, 5, 7.5, 10, 12.5], at: 1) - 0.1) < 1e-9)
    }
}
