// Views/RootView+Shell.swift
// Zephyr
//
// The two shells: the sidebar the Mac and a wide iPad share, and the tab bar of the iPhone and a narrow iPad window.

import SwiftUI
import ZephyrKit

/// The Mac's sidebar, and the iPad's at regular width without the Mac-only parts (the assistant, the rider switcher).
struct SidebarShell<Content: View>: View {
    @Environment(AppSession.self) private var app
    @Environment(Riders.self) private var riders: Riders?
    let style: ShellStyle
    @ViewBuilder let content: (AppTab) -> Content
    /// The sidebar folds away while Zephyr Ride rides, so the world has the window, and comes back as it was.
    @State private var columns = NavigationSplitViewVisibility.automatic
    @State private var columnsBeforeRide: NavigationSplitViewVisibility?

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            List(selection: Binding(get: { shown }, set: { if let tab = $0 { app.select(tab) } })) {
                ForEach(AppTab.tabs(signedIn: app.isSignedIn, style: style)) { tab in
                    Label(tab.title, systemImage: tab.symbol).tag(tab)
                }
            }
            .navigationTitle("Zephyr")
            .navigationSplitViewColumnWidth(min: 180, ideal: 210)
            #if os(macOS)
            .safeAreaInset(edge: .bottom) { riderSwitcher }
            #endif
        } detail: {
            // No sidebar button over a ride: the world has the screen until it ends.
            content(shown).toolbar(removing: app.zephyrRide != nil ? .sidebarToggle : nil)
        }
        .onChange(of: app.zephyrRide != nil, initial: true) { _, riding in foldSidebar(riding) }
        #if os(macOS)
        .toolbar {
            if app.isSignedIn {
                ToolbarItem(placement: .primaryAction) {
                    Toggle(isOn: Binding(get: { app.assistant.isPanelOpen }, set: { _ in app.perform(.toggleAssistant) })) {
                        Label("Assistant", systemImage: "sparkles")
                    }
                    .toggleStyle(.button)
                    .labelStyle(.iconOnly)
                    .help(app.assistant.isPanelOpen ? "Hide Assistant (⌃⌘A)" : "Show Assistant (⌃⌘A)")
                }
            }
        }
        #endif
    }

    private var shown: AppTab { AppTab.shown(app.selectedTab, signedIn: app.isSignedIn, style: style) }

    #if os(macOS)
    /// Who rides now, at the sidebar's foot; absent outside the multi-rider host (previews of a lone session).
    @ViewBuilder private var riderSwitcher: some View {
        if let riders {
            RiderSwitcher(active: riders.active, choices: riders.choices, isRiding: riders.isRiding,
                          switchTo: { rider in Task { await riders.switchTo(rider) } }, add: riders.addRider,
                          showPicker: riders.showPicker, startsAs: riders.startsWithoutAsking, askAtLaunch: riders.askAtLaunch)
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, Theme.Spacing.sm)
        }
    }
    #endif

    private func foldSidebar(_ riding: Bool) {
        if riding {
            columnsBeforeRide = columnsBeforeRide ?? columns
            columns = .detailOnly
        } else if let before = columnsBeforeRide {
            columns = before
            columnsBeforeRide = nil
        }
    }
}

/// The iPhone's tabs, and a narrow iPad window's.
struct TabBarShell<Content: View>: View {
    @Environment(AppSession.self) private var app
    @ViewBuilder let content: (AppTab) -> Content

    var body: some View {
        TabView(selection: Binding(get: { shown }, set: { app.select($0) })) {
            ForEach(AppTab.tabs(signedIn: app.isSignedIn, style: .tabBar)) { tab in
                Tab(tab.title, systemImage: tab.symbol, value: tab) { content(tab) }
            }
        }
    }

    private var shown: AppTab { AppTab.shown(app.selectedTab, signedIn: app.isSignedIn, style: .tabBar) }
}

#if os(iOS)
import UIKit

/// Whether this is an iPad, for the shell and the ride's layouts; read once, at the edge.
enum DeviceIdiom {
    @MainActor static var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }
}
#endif

#Preview("Root, iPad") {
    SidebarShell(style: .padSidebar) { tab in
        Text(tab.title).frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.background)
    }
    .environment(AppSession.preview())
    .frame(width: 1180, height: 820)
}
