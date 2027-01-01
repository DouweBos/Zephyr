// Views/SettingsView.swift
// Zephyr
//
// Account and sync, then (signed in) training, the rider, weather limits, Health, the calendar, connections (iPhone), trainer and
// sensors, appearance, privacy, Claude accounts and updates (Mac).

import SwiftUI
import ZephyrKit

struct SettingsView: View {
    @Environment(AppSession.self) private var app
    // The Mac's, not the rider's: one appearance for everyone on it.
    @AppStorage(ZephyrPreferences.Key.appearance, store: .standard) private var appearance = "system"
    @State private var showsSensors = LaunchOptions.settingsPage == "sensors"

    private var profile: Binding<AthleteProfile> {
        Binding(get: { app.training.profile }, set: { new in app.training.editProfile(new) })
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { scroller in
                Form {
                    AccountSection()
                    if app.isSignedIn {
                        TrainingFields(profile: profile)
                        Section {
                            NavigationLink { ShapeTrainingView() } label: {
                                Label("Shape your training", systemImage: "slider.horizontal.3")
                            }
                        } footer: {
                            Text(ShapeTrainingModel.summary(of: app.training.profile.trainingBias) ?? "More or less of each kind of training.")
                        }
                        RiderFields(profile: profile, estimatedFTP: app.training.estimate.eFTP,
                                    estimateNote: app.training.estimate.confidenceNote,
                                    fittedFatigueDays: app.training.fittedFatigueDays)
                        WeatherFields(thresholds: profile.weather)
                        HealthSettingsSection().id(SettingsFocus.health)
                        CalendarSettingsSection()
                    }
                    #if os(iOS)
                    if app.isSignedIn { Section("Services") {
                        NavigationLink { ConnectionsContent() } label: {
                            Label("Connections", systemImage: "link")
                        }
                        NavigationLink { LibraryContent() } label: {
                            Label("Workout library", systemImage: "books.vertical")
                        }
                        NavigationLink { SamplePlansContent() } label: {
                            Label("Sample plans", systemImage: AppTab.samplePlans.symbol)
                        }
                        Button { app.showPhoneAssistant() } label: { Label("Assistant", systemImage: "sparkles") }
                            .accessibilityHint("Asks Claude through Zephyr on your Mac")
                    } }
                    #endif
                    Section("Trainer and sensors") {
                        NavigationLink { SensorSettingsView() } label: {
                            Label("Trainer and sensors", systemImage: "dot.radiowaves.left.and.right")
                        }
                    }
                    Section("Appearance") {
                        Picker("Appearance", selection: $appearance) {
                            Text("System").tag("system")
                            Text("Light").tag("light")
                            Text("Dark").tag("dark")
                        }
                    }
                    PrivacySection()
                    #if os(macOS)
                    if app.isSignedIn { ClaudeAccountsSection() }
                    #endif
                    RideSection()
                    TrainerFeelSection()
                    #if os(macOS)
                    UpdatesSection()
                    #endif
                    Section {
                        if app.isSignedIn { Button("Show onboarding again") { app.showsOnboarding = true } }
                    } footer: {
                        Text("Zephyr \(Bundle.main.shortVersion) (\(Bundle.main.buildNumber))")
                    }
                }
                .formStyle(.grouped)
                .navigationTitle("Settings")
                .navigationDestination(isPresented: $showsSensors) { SensorSettingsView() }
                .task(id: app.settingsFocus) {
                    guard let focus = app.settingsFocus else { return }
                    withAnimation { scroller.scrollTo(focus, anchor: .top) }
                    app.settingsFocusShown()
                }
            }
        }
    }
}

private struct AccountSection: View {
    @Environment(AppSession.self) private var app

    private var account: AccountStore { app.account }

    var body: some View {
        Section {
            switch account.phase {
            case .loading:
                ProgressView()
            case .signedIn:
                if let profile = account.profile {
                    HStack(spacing: Theme.Spacing.md) {
                        RiderInitials(profile: profile)
                        VStack(alignment: .leading) {
                            Text(profile.displayName).font(.rowTitle)
                            if let email = profile.email { Text(email).font(.caption).foregroundStyle(Theme.textSecondary) }
                        }
                    }
                }
                LabeledContent("Sync") {
                    if account.isSyncing {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(account.lastSync.map { $0.formatted(.relative(presentation: .named)) } ?? "Not yet")
                    }
                }
                Button("Sync now") { app.perform(.syncNow) }
                Button("Sign out", role: .destructive) { app.perform(.signOut) }
                Text("Signing out removes your plan, rides and settings from this device; they stay in your account.")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            case .signedOut, .signingIn:
                Text("Sign in to get a plan fitted to you, synced across iPhone and Mac, with Strava, Garmin and Zwift.")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                Button("Sign in") { app.showsSignIn = true }
            }
            if let error = account.error {
                Text(error).font(.caption).foregroundStyle(Theme.danger)
            }
        } header: {
            Text("Account")
        }
    }
}

/// The install's telemetry consent, the same choice and words as Argus's.
private struct PrivacySection: View {
    @Environment(AppSession.self) private var app

    var body: some View {
        Section("Privacy") {
            Toggle(isOn: Binding(get: { app.sharesUsageData }, set: { app.setSharesUsageData($0) })) {
                Text("Anonymous usage & crash reports")
                Text(PrivacyCopy.settingsFooter)
            }
        }
    }
}

private struct RideSection: View {
    @AppStorage(ZephyrPreferences.Key.ridesFullScreen, store: .standard) private var fullScreen = true
    @AppStorage(ZephyrPreferences.Key.ridesFlat, store: .standard) private var ridesFlat = false
    @AppStorage(ZephyrPreferences.Key.showsNameTags) private var showsNameTags = true
    @AppStorage(ZephyrPreferences.Key.rideHUDLayout) private var layout = RideHUDLayout.standard
    @AppStorage(ZephyrPreferences.Key.worldClock) private var clock = RideConditions.defaultClock
    @AppStorage(ZephyrPreferences.Key.worldWeather) private var weather = RideConditions.defaultWeather
    @AppStorage(ZephyrPreferences.Key.rideVolume) private var volume = RideConditions.defaultVolume
    @AppStorage(ZephyrPreferences.Key.rideSound) private var sound = RideConditions.defaultSound
    @AppStorage(ZephyrPreferences.Key.ridesStartMuted, store: .standard) private var startsMuted = false
    @AppStorage(ZephyrPreferences.Key.rideFrameRate, store: .standard) private var frameRate = RideFrameRate.auto

    var body: some View {
        Section {
            NavigationLink { GarageView() } label: { Label("Garage", systemImage: "bicycle") }
            #if os(macOS)
            Toggle("Full screen while riding", isOn: $fullScreen)
            #endif
            Toggle(isOn: $ridesFlat) {
                Text("Flat ride view")
                Text("Ride on the numbers and a map instead of Zephyr World: for an older Mac or a smaller screen, and on an "
                    + "iPad or iPhone, Numbers only, for battery and heat.")
            }
            #if os(iOS)
            Picker(selection: $frameRate) {
                ForEach(RideFrameRate.allCases) { Text($0.title).tag($0) }
            } label: {
                Text("Frame rate")
                Text("Rides run at one steady rate. Auto rides at 60 fps and drops to 30 when the device runs hot or in "
                    + "Low Power Mode.")
            }
            #endif
            Toggle("Names over riders", isOn: $showsNameTags)
            Picker("Ride screen", selection: $layout) {
                ForEach(RideHUDLayout.allCases) { Text($0.title).tag($0) }
            }
            Picker("Time of day", selection: $clock) {
                ForEach(WorldClock.allCases) { Text($0.title).tag($0) }
            }
            Picker("Weather", selection: $weather) {
                ForEach(WorldWeather.allCases) { Text($0.title).tag($0) }
            }
            Picker("Ride sound", selection: $sound) {
                ForEach(SoundMode.allCases) { Text($0.title).tag($0) }
            }
            Slider(value: $volume, in: 0...1) {
                Text("Volume")
            } minimumValueLabel: {
                Image(systemName: "speaker.fill").accessibilityHidden(true)
            } maximumValueLabel: {
                Image(systemName: "speaker.wave.3.fill").accessibilityHidden(true)
            }
            .disabled(sound == .off)
            .accessibilityLabel("Ride sound volume")
            Toggle(isOn: $startsMuted) {
                Text("Start rides muted")
                Text("Every ride opens silent; the sound button or M brings back the ride sound.")
            }
        } header: {
            Text("Zephyr Ride")
        } footer: {
            Text("A ride takes the whole screen when it opens and gives it back when it ends. Esc leaves full screen. "
                + "Names show each nearby rider's name and w/kg over their head. "
                + "Simple shows the big numbers and your ride's averages; Advanced adds the map, the group, segments, the "
                + "road ahead and a graph of the whole ride (V switches mid-ride). "
                + "Day cycle starts every ride mid-morning and turns a day every two hours, with a short night; "
                + "Today's weather follows the forecast where you are. The time "
                + "and weather are scenery: they never change the resistance or your speed. Change them mid-ride from the "
                + "ride's controls. Chimes only keeps the interval, segment and finish bells and silences the rest; "
                + "M mutes mid-ride.")
        }
    }
}

#if os(macOS)
private struct UpdatesSection: View {
    @Environment(AppUpdater.self) private var updater
    @AppStorage(ZephyrPreferences.Key.receivesBetaUpdates, store: .standard) private var receivesBeta = false

    var body: some View {
        Section("Updates") {
            Toggle("Receive beta updates", isOn: $receivesBeta)
            Button("Check for Updates") { updater.checkForUpdates() }
                .disabled(!updater.canCheckForUpdates)
        }
    }
}
#endif

extension Bundle {
    var shortVersion: String { object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0.0" }
    var buildNumber: String { object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0" }
}

#Preview("Settings") {
    SettingsView()
        .environment(AppSession.preview())
        #if os(macOS)
        .environment(AppUpdater())
        #endif
}

#Preview("Settings, signed out") {
    SettingsView()
        .environment(AppSession.mock(signedIn: false))
        #if os(macOS)
        .environment(AppUpdater())
        #endif
}
