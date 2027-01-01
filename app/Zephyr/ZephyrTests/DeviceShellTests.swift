import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// The iPad's shell: the Mac's sidebar at regular width, the iPhone's tabs at compact. Run on the Mac, where the same
/// choices are plain values.
@MainActor
struct DeviceShellTests {
    @Test func regularWidthIPadGetsTheMacsSidebarWithoutTheEdgeRemote() {
        let style = ShellStyle.iOS(isPad: true, regularWidth: true)
        #expect(style == .padSidebar && style.isSidebar)
        let tabs = AppTab.tabs(signedIn: true, style: style)
        #expect(tabs == [.today, .plan, .progress, .zephyrRide, .library, .samplePlans, .connections, .settings])
        #expect(!tabs.contains(.remote))
    }

    @Test func compactWidthGetsThePhonesTabs() {
        #expect(ShellStyle.iOS(isPad: true, regularWidth: false) == .tabBar)
        // An iPhone Max is regular in landscape but keeps its tabs.
        #expect(ShellStyle.iOS(isPad: false, regularWidth: true) == .tabBar)
        #expect(AppTab.tabs(signedIn: true, style: .tabBar) == [.today, .plan, .progress, .zephyrRide, .settings])
    }

    @Test func signedOutKeepsBrowsingAndZephyrRide() {
        #expect(AppTab.tabs(signedIn: false, style: .padSidebar) == [.samplePlans, .library, .zephyrRide, .settings])
        #expect(AppTab.tabs(signedIn: false, style: .tabBar) == [.samplePlans, .library, .zephyrRide, .settings])
    }

    @Test func aScreenTheTabsLackFallsBackToToday() {
        #expect(AppTab.shown(.library, signedIn: true, style: .tabBar) == .today)
        #expect(AppTab.shown(.connections, signedIn: true, style: .tabBar) == .today)
        #expect(AppTab.shown(.library, signedIn: true, style: .padSidebar) == .library)
        #expect(AppTab.shown(.plan, signedIn: false, style: .tabBar) == .samplePlans)
        #expect(AppTab.shown(.zephyrRide, signedIn: true, style: .tabBar) == .zephyrRide)
    }

    @Test func theMacKeepsItsSidebar() {
        #expect(AppTab.tabs(signedIn: true, style: .macSidebar)
            == [.today, .plan, .progress, .zephyrRide, .library, .samplePlans, .connections, .remote])
        #expect(AppTab.tabs(signedIn: false, style: .macSidebar) == [.samplePlans, .library, .zephyrRide])
        #expect(AppTab.tabs(signedIn: true) == AppTab.tabs(signedIn: true, style: .macSidebar))
        // The Mac reports no size class, so its screens never split into the iPad's columns.
        #expect(!WideColumns.fits(regular: false, width: 1600))
    }

    @Test func planOpensASessionBesideTheWeeks() throws {
        let app = AppSession.mock()
        #expect(WideColumns.fits(regular: true, width: 1180))
        #expect(!WideColumns.fits(regular: true, width: 700))
        let weeks = app.training.plan.weeks
        let today = Calendar.training.startOfDay(for: .now)
        let next = try #require(weeks.flatMap(\.sessions).sorted { $0.date < $1.date }
            .first { $0.status == .planned && $0.date >= today })
        #expect(WideColumns.planDetail(open: nil, weeks: weeks, now: .now) == next.id)
        let other = try #require(weeks.flatMap(\.sessions).last)
        app.openSession(other.id)
        #expect(WideColumns.planDetail(open: app.openSessionID, weeks: weeks, now: .now) == other.id)
    }
}
