// Views/RootView.swift
// Zephyr
//
// The shell: a tab bar on iPhone, a sidebar on the Mac and iPad, and the sheets every tab can raise.
// Signed out it's read only: sample plans and the catalog.

import SwiftUI
import ZephyrKit

struct RootView: View {
    @Environment(AppSession.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass
    /// The sidebar folds away while Zephyr Ride rides, so the world has the window, and comes back as it was.
    @State private var columns = NavigationSplitViewVisibility.automatic
    @State private var columnsBeforeRide: NavigationSplitViewVisibility?

    var body: some View {
        @Bindable var app = app
        Group {
            if app.account.phase == .loading {
                ProgressView("Loading")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.background)
            } else if sizeClass == .compact {
                tabs
            } else {
                sidebar
            }
        }
        .tint(Theme.accent)
        .overlay(alignment: .bottom) { toast }
        #if os(iOS)
        .overlay(alignment: .top) { rideRemoteBanner }
        .fullScreenCover(isPresented: Binding(get: { app.showsRideRemote }, set: { if !$0 { app.closeRideRemote() } })) {
            RideRemoteView(status: app.rideRemoteClient.status, send: app.sendRideRemote, close: app.closeRideRemote)
        }
        #endif
        .sheet(item: Binding(get: { app.strength }, set: { if $0 == nil { app.closeStrength() } })) { target in
            StrengthSessionView(target: target, training: app.training)
        }
        .rideCover(isPresented: Binding(get: { app.ride != nil }, set: { if !$0 { app.closeRide() } })) {
            if let ride = app.ride { IndoorRideView(ride: ride) }
        }
        .sheet(isPresented: $app.showsSignIn) { SignInView() }
        .onboardingCover(isPresented: $app.showsOnboarding) { OnboardingView(seed: app.onboardingSeed) }
    }

    private var tabs: some View {
        @Bindable var app = app
        return TabView(selection: $app.selectedTab) {
            ForEach(AppTab.tabs(signedIn: app.isSignedIn, compact: true)) { tab in
                Tab(tab.title, systemImage: tab.symbol, value: tab) { content(for: tab) }
            }
        }
    }

    private var sidebar: some View {
        @Bindable var app = app
        return NavigationSplitView(columnVisibility: $columns) {
            List(selection: Binding(get: { app.selectedTab }, set: { if let tab = $0 { app.select(tab) } })) {
                ForEach(AppTab.tabs(signedIn: app.isSignedIn, compact: false)) { tab in
                    Label(tab.title, systemImage: tab.symbol).tag(tab)
                }
            }
            .navigationTitle("Zephyr")
            .navigationSplitViewColumnWidth(min: 180, ideal: 210)
        } detail: {
            content(for: app.selectedTab)
        }
        .onChange(of: app.zephyrRide != nil, initial: true) { _, riding in foldSidebar(riding) }
    }

    private func foldSidebar(_ riding: Bool) {
        if riding {
            columnsBeforeRide = columnsBeforeRide ?? columns
            columns = .detailOnly
        } else if let before = columnsBeforeRide {
            columns = before
            columnsBeforeRide = nil
        }
    }

    @ViewBuilder private func content(for tab: AppTab) -> some View {
        switch tab {
        case .samplePlans: SamplePlansView()
        case .today: TodayView()
        case .plan: PlanView()
        case .progress: ProgressScreen()
        case .zephyrRide: ZephyrRideView()
        case .library: LibraryView()
        case .connections: ConnectionsView()
        case .remote: RemoteView()
        case .settings: SettingsView()
        }
    }

    #if os(iOS)
    @ViewBuilder private var rideRemoteBanner: some View {
        if let status = app.rideRemoteClient.status, !app.showsRideRemote, app.ride == nil {
            RideRemoteBanner(status: status, open: app.openRideRemote)
                .padding(.horizontal, Theme.Spacing.lg)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
    #endif

    @ViewBuilder private var toast: some View {
        if let message = app.toast {
            GlassToast(symbol: "checkmark.circle", message: message, onDismiss: { app.dismissToast() })
                .padding(.horizontal, Theme.Spacing.lg)
                .padding(.bottom, sizeClass == .compact ? 64 : Theme.Spacing.xl)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

extension View {
    /// Full screen on iPhone and iPad; a large sheet on the Mac.
    func rideCover<Content: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) -> some View {
        #if os(iOS)
        fullScreenCover(isPresented: isPresented, content: content)
        #else
        sheet(isPresented: isPresented) { content().frame(minWidth: 780, idealWidth: 960, minHeight: 560, idealHeight: 700) }
        #endif
    }

    func onboardingCover<Content: View>(isPresented: Binding<Bool>, @ViewBuilder content: @escaping () -> Content) -> some View {
        #if os(iOS)
        fullScreenCover(isPresented: isPresented, content: content)
        #else
        sheet(isPresented: isPresented) { content().frame(width: 620, height: 680) }
        #endif
    }
}

#Preview("Root") {
    RootView().environment(AppSession.preview())
}
