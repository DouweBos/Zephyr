// Models/AppTab.swift
// Zephyr
//
// Top-level destinations: tabs on iPhone and a narrow iPad, sidebar items on the Mac and a wide iPad.

import Foundation

enum AppTab: String, CaseIterable, Identifiable, Hashable {
    case samplePlans, today, plan, progress, zephyrRide, library, connections, remote, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .samplePlans: "Sample Plans"
        case .today: "Today"
        case .plan: "Plan"
        case .progress: "Progress"
        case .zephyrRide: "Zephyr Ride"
        case .library: "Library"
        case .connections: "Connections"
        case .remote: "Edge Remote"
        case .settings: "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .samplePlans: "rectangle.stack"
        case .today: "sun.horizon"
        case .plan: "calendar"
        case .progress: "chart.xyaxis.line"
        case .zephyrRide: "bicycle"
        case .library: "books.vertical"
        case .connections: "link"
        case .remote: "applewatch.radiowaves.left.and.right"
        case .settings: "gearshape"
        }
    }

    /// Whether planned rides go to Zephyr Ride's world: everywhere Zephyr Ride is a destination.
    static var ridesInTheWorld: Bool { tabs(signedIn: true).contains(.zephyrRide) }

    /// Every destination this platform's shell can show: the Mac's sidebar, or on iOS the iPad's sidebar, which holds
    /// the iPhone's tabs too. What a tab bar lacks it reaches from Plan and Settings.
    static func tabs(signedIn: Bool) -> [AppTab] {
        #if os(macOS)
        tabs(signedIn: signedIn, style: .macSidebar)
        #else
        tabs(signedIn: signedIn, style: .padSidebar)
        #endif
    }

    /// Signed out, only browsing: sample plans, the catalog and Zephyr Ride, which needs no account (and, outside the
    /// Mac, Settings to sign in). The Mac keeps settings in its Settings window and alone has the Edge Remote. On the
    /// tab bar sample plans, library and connections are reached from Plan and Settings.
    static func tabs(signedIn: Bool, style: ShellStyle) -> [AppTab] {
        switch style {
        case .macSidebar:
            signedIn ? [.today, .plan, .progress, .zephyrRide, .library, .samplePlans, .connections, .remote]
                : [.samplePlans, .library, .zephyrRide]
        case .padSidebar:
            signedIn ? [.today, .plan, .progress, .zephyrRide, .library, .samplePlans, .connections, .settings]
                : [.samplePlans, .library, .zephyrRide, .settings]
        case .tabBar:
            signedIn ? [.today, .plan, .progress, .zephyrRide, .settings] : [.samplePlans, .library, .zephyrRide, .settings]
        }
    }

    /// The destination a shell shows for `selected`: itself where it has it, otherwise its first (Today, or Sample Plans
    /// signed out), as when an iPad window narrows to the tab bar on Library.
    static func shown(_ selected: AppTab, signedIn: Bool, style: ShellStyle) -> AppTab {
        let tabs = tabs(signedIn: signedIn, style: style)
        return tabs.contains(selected) ? selected : tabs[0]
    }
}

/// How the shell lays out its destinations: the Mac's sidebar, the iPad's at regular width, or the tab bar on the iPhone
/// and a compact iPad window (Slide Over, the narrow side of Split View).
enum ShellStyle: Equatable {
    case macSidebar, padSidebar, tabBar

    /// On iOS: the sidebar only on an iPad at regular width; an iPhone Max is regular in landscape but stays on tabs.
    static func iOS(isPad: Bool, regularWidth: Bool) -> ShellStyle { isPad && regularWidth ? .padSidebar : .tabBar }

    var isSidebar: Bool { self != .tabBar }
}

/// A section Settings scrolls to when another screen links there.
enum SettingsFocus: String, Hashable {
    case health
}
