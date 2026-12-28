// ZephyrWidgets/ZephyrWidgetsBundle.swift
// Zephyr
//
// The iPhone's widget extension: for now only the Live Activity of a ride on the Mac.

import SwiftUI
import WidgetKit

@main
struct ZephyrWidgetsBundle: WidgetBundle {
    var body: some Widget {
        CompanionLiveActivity()
    }
}
