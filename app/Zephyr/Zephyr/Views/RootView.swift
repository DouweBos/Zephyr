// Views/RootView.swift
// Zephyr
//
// The shell: a tab bar on iPhone, a sidebar on the Mac, and the sheets every tab can raise.
// Signed out it's read only: sample plans and the catalog.

import SwiftUI
import ZephyrKit

struct RootView: View {
    @Environment(AppSession.self) private var app
    @Environment(Riders.self) private var riders: Riders?
    #if os(macOS)
    /// The sidebar folds away while Zephyr Ride rides, so the world has the window, and comes back as it was.
    @State private var columns = NavigationSplitViewVisibility.automatic
    @State private var columnsBeforeRide: NavigationSplitViewVisibility?
    #endif

    var body: some View {
        @Bindable var app = app
        Group {
            if app.account.phase == .loading {
                ProgressView("Loading")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.background)
            } else {
                #if os(iOS)
                tabs
                #else
                DockedPanelSplit(showsPanel: showsAssistant,
                                 width: Binding(get: { app.assistant.panelWidth }, set: { app.assistant.panelWidth = $0 })) {
                    sidebar
                } panel: {
                    AssistantPanel()
                }
                .animation(.snappy, value: showsAssistant)
                #endif
            }
        }
        .tint(Theme.accent)
        .overlay(alignment: .bottom) { toast }
        #if os(iOS)
        .overlay(alignment: .top) { rideRemoteBanner }
        .fullScreenCover(isPresented: Binding(get: { app.showsRideRemote }, set: { if !$0 { app.closeRideRemote() } })) {
            RideRemoteView(status: app.rideRemoteClient.status, course: app.rideRemoteClient.course,
                           macVersion: app.rideRemoteClient.macVersion, isReconnecting: app.rideRemoteClient.isReconnecting,
                           macName: app.rideRemoteClient.macName, isWatchOnly: app.rideRemoteClient.isWatchOnly,
                           send: app.sendRideRemote, close: app.closeRideRemote)
        }
        #endif
        .sheet(item: Binding(get: { app.strength }, set: { if $0 == nil { app.closeStrength() } })) { target in
            StrengthSessionView(target: target, training: app.training)
        }
        .rideCover(isPresented: Binding(get: { app.ride != nil }, set: { if !$0 { app.closeRide() } })) {
            if let ride = app.ride { IndoorRideView(ride: ride) }
        }
        .sheet(isPresented: Binding(get: { app.unfinishedRide != nil }, set: { _ in })) {
            if let checkpoint = app.unfinishedRide {
                UnfinishedRideCard(summary: checkpoint.summary, resume: app.resumeUnfinishedRide, save: app.saveUnfinishedRide,
                                   discard: app.discardUnfinishedRide)
                    .interactiveDismissDisabled()
            }
        }
        .sheet(isPresented: $app.showsSignIn, onDismiss: app.signInDismissed) { SignInView() }
        .sheet(item: Binding(get: { app.account.planChoice.map(PlanChoiceItem.init) }, set: { _ in })) { item in
            PlanChoiceCard(choice: item.choice, keepThisDevice: { app.choosePlan(keepThisDevice: true) },
                           useAccount: { app.choosePlan(keepThisDevice: false) })
                .interactiveDismissDisabled()
        }
        .sheet(item: Binding(get: { app.openedLink }, set: { app.openedLink = $0 })) { OpenedLinkSheet(link: $0) }
        #if os(iOS)
        .sheet(isPresented: Binding(get: { app.rideRemoteClient.assistant.isShown }, set: { if !$0 { app.hidePhoneAssistant() } })) {
            PhoneAssistantSheet(assistant: app.rideRemoteClient.assistant)
        }
        #endif
        .workoutImport(Binding(get: { app.openedWorkoutFile }, set: { if $0 == nil { app.closeWorkoutFile() } }))
        .onboardingCover(isPresented: $app.showsOnboarding) { OnboardingView(seed: app.onboardingSeed, asksConsent: app.asksUsageConsent) }
    }

    #if os(iOS)
    private var tabs: some View {
        @Bindable var app = app
        return TabView(selection: $app.selectedTab) {
            ForEach(AppTab.tabs(signedIn: app.isSignedIn)) { tab in
                Tab(tab.title, systemImage: tab.symbol, value: tab) { content(for: tab) }
            }
        }
    }

    #else
    private var sidebar: some View {
        @Bindable var app = app
        return NavigationSplitView(columnVisibility: $columns) {
            List(selection: Binding(get: { app.selectedTab }, set: { if let tab = $0 { app.select(tab) } })) {
                ForEach(AppTab.tabs(signedIn: app.isSignedIn)) { tab in
                    Label(tab.title, systemImage: tab.symbol).tag(tab)
                }
            }
            .navigationTitle("Zephyr")
            .navigationSplitViewColumnWidth(min: 180, ideal: 210)
            .safeAreaInset(edge: .bottom) { riderSwitcher }
        } detail: {
            content(for: app.selectedTab)
        }
        .onChange(of: app.zephyrRide != nil, initial: true) { _, riding in foldSidebar(riding) }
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
    }

    /// Docked beside every screen once signed in; Zephyr Ride's world takes the whole window.
    private var showsAssistant: Bool {
        app.isSignedIn && app.assistant.isPanelOpen && app.zephyrRide == nil
    }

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

    private func foldSidebar(_ riding: Bool) {
        if riding {
            columnsBeforeRide = columnsBeforeRide ?? columns
            columns = .detailOnly
        } else if let before = columnsBeforeRide {
            columns = before
            columnsBeforeRide = nil
        }
    }
    #endif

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

    /// Clear of the tab bar on iPhone.
    #if os(iOS)
    private static let toastInset: CGFloat = 64
    #else
    private static let toastInset = Theme.Spacing.xl
    #endif

    @ViewBuilder private var toast: some View {
        if let message = app.toast {
            GlassToast(symbol: "checkmark.circle", message: message, onDismiss: { app.dismissToast() })
                .padding(.horizontal, Theme.Spacing.lg)
                .padding(.bottom, Self.toastInset)
                .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

extension View {
    /// Full screen on iPhone; a large sheet on the Mac.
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
