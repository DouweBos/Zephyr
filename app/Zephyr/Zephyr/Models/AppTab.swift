// Models/AppTab.swift
// Zephyr
//
// Top-level destinations: tabs on iPhone, sidebar items on the Mac and iPad.

import Foundation

enum AppTab: String, CaseIterable, Identifiable, Hashable {
    case today, plan, progress, library, connections, remote, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .today: "Today"
        case .plan: "Plan"
        case .progress: "Progress"
        case .library: "Library"
        case .connections: "Connections"
        case .remote: "Edge Remote"
        case .settings: "Settings"
        }
    }

    var symbol: String {
        switch self {
        case .today: "sun.horizon"
        case .plan: "calendar"
        case .progress: "chart.xyaxis.line"
        case .library: "books.vertical"
        case .connections: "link"
        case .remote: "applewatch.radiowaves.left.and.right"
        case .settings: "gearshape"
        }
    }

    /// iPhone's tab bar: library and connections are reached from Plan and Settings there.
    static var phoneTabs: [AppTab] { [.today, .plan, .progress, .settings] }

    /// The Mac's sidebar; settings live in the Settings window.
    static var sidebarTabs: [AppTab] {
        #if os(macOS)
        [.today, .plan, .progress, .library, .connections, .remote]
        #else
        [.today, .plan, .progress, .library, .connections, .settings]
        #endif
    }
}
