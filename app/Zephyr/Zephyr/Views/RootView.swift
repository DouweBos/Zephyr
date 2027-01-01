// Views/RootView.swift
// Zephyr
//
// The shell: a sidebar on the Mac and a wide iPad, a tab bar on iPhone and a narrow iPad, and the sheets every tab can raise.
// Signed out it's read only: sample plans and the catalog.

import SwiftUI
import ZephyrKit

struct RootView: View {
    @Environment(AppSession.self) private var app
    #if os(iOS)
    @Environment(\.horizontalSizeClass) private var sizeClass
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
                if style.isSidebar {
                    SidebarShell(style: style) { content(for: $0) }
                } else {
                    TabBarShell { content(for: $0) }
                }
                #else
                DockedPanelSplit(showsPanel: showsAssistant,
                                 width: Binding(get: { app.assistant.panelWidth }, set: { app.assistant.panelWidth = $0 })) {
                    SidebarShell(style: .macSidebar) { content(for: $0) }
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
        // A ride on the device has the whole screen, clock and all.
        .statusBarHidden(app.zephyrRide != nil)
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
    /// The iPad's sidebar only at regular width: Slide Over and the narrow side of Split View get the iPhone's tabs.
    private var style: ShellStyle { .iOS(isPad: DeviceIdiom.isPad, regularWidth: sizeClass == .regular) }
    #else
    /// Docked beside every screen once signed in; Zephyr Ride's world takes the whole window.
    private var showsAssistant: Bool {
        app.isSignedIn && app.assistant.isPanelOpen && app.zephyrRide == nil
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
        if let status = app.rideRemoteClient.status, app.offersRideRemote {
            RideRemoteBanner(status: status, open: app.openRideRemote)
                .padding(.horizontal, Theme.Spacing.lg)
                .transition(.move(edge: .top).combined(with: .opacity))
        }
    }
    #endif

    /// Clear of the tab bar on iPhone and a narrow iPad.
    private var toastInset: CGFloat {
        #if os(iOS)
        style.isSidebar ? Theme.Spacing.xl : 64
        #else
        Theme.Spacing.xl
        #endif
    }

    @ViewBuilder private var toast: some View {
        if let message = app.toast {
            GlassToast(symbol: "checkmark.circle", message: message, onDismiss: { app.dismissToast() })
                .padding(.horizontal, Theme.Spacing.lg)
                .padding(.bottom, toastInset)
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
