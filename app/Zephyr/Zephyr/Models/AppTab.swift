// Models/AppTab.swift
// Zephyr
//
// Top-level destinations: tabs on iPhone, sidebar items on the Mac and iPad.

import Foundation

enum AppTab: String, CaseIterable, Identifiable, Hashable {
    case samplePlans, today, plan, progress, library, connections, remote, settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .samplePlans: "Sample Plans"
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
        case .samplePlans: "rectangle.stack"
        case .today: "sun.horizon"
        case .plan: "calendar"
        case .progress: "chart.xyaxis.line"
        case .library: "books.vertical"
        case .connections: "link"
        case .remote: "applewatch.radiowaves.left.and.right"
        case .settings: "gearshape"
        }
    }

    /// Signed out, only browsing: sample plans and the catalog (and, outside the Mac, Settings to sign in).
    /// Signed in on iPhone, sample plans, library and connections are reached from Plan and Settings; the Mac keeps
    /// settings in the Settings window. Sample plans stay so riders can compare focuses before changing theirs.
    static func tabs(signedIn: Bool, compact: Bool) -> [AppTab] {
        #if os(macOS)
        signedIn ? [.today, .plan, .progress, .library, .samplePlans, .connections, .remote] : [.samplePlans, .library]
        #else
        switch (signedIn, compact) {
        case (false, _): [.samplePlans, .library, .settings]
        case (true, true): [.today, .plan, .progress, .settings]
        case (true, false): [.today, .plan, .progress, .library, .samplePlans, .connections, .settings]
        }
        #endif
    }
}
