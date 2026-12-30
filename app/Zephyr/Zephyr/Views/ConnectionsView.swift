// Views/ConnectionsView.swift
// Zephyr
//
// Strava, Garmin, Zwift and intervals.icu: connect each through the Worker's OAuth, import rides and send the coming week.

import AuthenticationServices
import SwiftUI
import UniformTypeIdentifiers
import ZephyrKit

struct ConnectionsView: View {
    var body: some View {
        NavigationStack { ConnectionsContent() }
    }
}

struct ConnectionsContent: View {
    @Environment(AppSession.self) private var app
    @Environment(\.webAuthenticationSession) private var webAuth
    @State private var connecting: ProviderID?
    @State private var choosingRideFile = false

    private var connections: ConnectionsStore { app.connections }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                if !app.account.isSignedIn && !app.isMock {
                    Banner(symbol: "person.crop.circle.badge.exclamationmark",
                           message: "Sign in to connect services. Your tokens stay on Zephyr's server, never on this device.",
                           actionTitle: "Sign in", action: { app.showsSignIn = true })
                }
                ForEach(connections.providers, id: \.providerID) { provider in
                    ProviderCard(provider: provider, isConnecting: connecting == provider.providerID,
                                 lastDelivery: connections.lastDelivery(provider.providerID),
                                 pushesPlan: pushesPlan(provider),
                                 lastCalendarSync: connections.lastCalendarSync(provider.providerID),
                                 connect: { connect(provider.providerID) },
                                 disconnect: { Task { await connections.disconnect(provider.providerID) } })
                }
                #if os(macOS)
                ZwiftFolderCard(state: connections.zwiftFolder, profiles: connections.zwiftProfiles,
                                profile: connections.zwiftProfile,
                                choose: { id in Task { await connections.chooseZwiftProfile(id) } },
                                sync: { Task { await connections.syncZwiftFolder() } })
                #endif
                actions
            }
            .padding(Theme.Spacing.lg)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .navigationTitle("Connections")
        .task { await connections.refreshStatuses() }
        .fileImporter(isPresented: $choosingRideFile, allowedContentTypes: UTType.rideFiles) { result in
            guard case .success(let url) = result else { return }
            Task {
                await connections.importRideFile(url)
                report()
            }
        }
        .alert(pastRidesTitle, isPresented: Binding(get: { connections.pastRidesOffer != nil }, set: { if !$0 { connections.declinePastRides() } })) {
            Button("Upload rides") { Task { await connections.uploadPastRides(); report() } }
            Button("Not now", role: .cancel) { connections.declinePastRides() }
        } message: {
            Text(Self.pastRidesMessage)
        }
    }

    private var pastRidesTitle: String {
        "Upload your last \(ConnectionsStore.pastRidesDays) days to \(connections.pastRidesOffer?.name ?? "it")?"
    }

    static let pastRidesMessage = "Your rides recorded in Zephyr from the last \(ConnectionsStore.pastRidesDays) days go up once, so its "
        + "fitness chart starts with them. Rides from now on go up after each ride either way. Asked only this once."

    private var actions: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Button { app.perform(.importActivities) } label: {
                    Label(connections.isImporting ? "Importing" : "Import rides", systemImage: "arrow.down.circle")
                }
                .disabled(connections.isImporting)
                Button { choosingRideFile = true } label: {
                    Label(connections.isImportingFile ? "Importing" : "Import a ride file", systemImage: "doc.badge.plus")
                }
                .disabled(connections.isImportingFile || !app.isSignedIn)
                Button { app.perform(.sendWorkouts) } label: {
                    Label("Send the next 7 days", systemImage: "paperplane")
                }
                if connections.isUploadingPastRides {
                    ProgressView().controlSize(.small).accessibilityLabel("Uploading past rides")
                }
            }
            .buttonStyle(.bordered)
            if let lastImport = connections.lastImport {
                Text("Last import \(lastImport.formatted(.relative(presentation: .named)))")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            Text("A .fit, .gpx or .tcx ride file joins your rides and goes on to the services that take rides.")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
            if !connections.pushDestinations.isEmpty {
                Toggle("Send changed workouts after a replan", isOn: Binding(
                    get: { connections.autoSend },
                    set: { on in Task { await connections.setAutoSend(on); report() } }))
                    .toggleStyle(.switch)
                    .tint(Theme.accent)
                    .font(.subheadline)
                Text("When your plan changes, on any device, \(destinationNames) get the rides that changed.")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    private var destinationNames: String {
        ListFormatter.localizedString(byJoining: connections.pushDestinations.map(\.providerID.name))
    }

    /// The calendar opt-in, for a connected provider that has a calendar.
    private func pushesPlan(_ provider: ProviderConnection) -> Binding<Bool>? {
        let id = provider.providerID
        guard provider.capabilities.contains(.calendar), provider.status.isConnected else { return nil }
        return Binding(get: { connections.pushesPlan(to: id) },
                       set: { on in Task { await connections.setPushesPlan(on, to: id); report() } })
    }

    private func connect(_ id: ProviderID) {
        connecting = id
        Task {
            defer { connecting = nil }
            await connections.connect(id, webAuth: webAuth)
            report()
        }
    }

    private func report() {
        if let message = connections.message {
            app.show(message)
            connections.dismissMessage()
        }
    }
}

extension ConnectionsStore {
    /// A provider's OAuth: the mock hands back its callback directly, real providers go through the browser.
    func connect(_ id: ProviderID, webAuth: WebAuthenticationSession) async {
        guard let url = await authorizationURL(for: id) else { return }
        if url.scheme == "zephyr" {
            await handleCallback(url)
        } else if let callback = try? await webAuth.authenticate(using: url, callbackURLScheme: "zephyr",
                                                                 preferredBrowserSession: .shared) {
            await handleCallback(callback)
        }
    }
}

#if os(macOS)
struct ZwiftFolderCard: View {
    let state: ConnectionsStore.ZwiftFolderState
    /// Zwift's numbered profile folders; with several, each rider picks their own.
    var profiles: [String] = []
    var profile: String?
    var choose: (String) -> Void = { _ in }
    let sync: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Label("Zwift workouts folder", systemImage: "folder").font(.cardTitle)
                Spacer()
                Button("Sync now", action: sync).buttonStyle(.bordered)
            }
            Text(detail).font(.subheadline).foregroundStyle(Theme.textSecondary)
            if profiles.count > 1 {
                Picker("Your Zwift profile", selection: Binding(get: { profile ?? "" }, set: choose)) {
                    if profile == nil { Text("Pick yours").tag("") }
                    ForEach(profiles, id: \.self) { Text("Zwift profile \($0)").tag($0) }
                }
                .accessibilityHint("The numbered folder Zwift keeps for your Zwift account; riders sharing this Mac each pick their own")
                if profile == nil {
                    Text("Zwift keeps a folder per account. Pick yours so your workouts don't land in another rider's Zwift.")
                        .font(.caption)
                        .foregroundStyle(Theme.warning)
                }
            }
            Text("Without Zwift partner access, Zephyr writes the next 7 days of indoor sessions as .zwo files "
                 + "where Zwift finds them, in your watts.")
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
        .card()
    }

    private var detail: String {
        switch state {
        case .off: return "Not synced yet."
        case .synced(let url, let count, let date):
            let when = date.formatted(.relative(presentation: .named))
            return "\(count) \(count == 1 ? "workout" : "workouts") in \(url.path(percentEncoded: false)), \(when)"
        case .failed(let reason): return reason
        }
    }
}
#endif

#Preview("Connections") {
    ConnectionsView().environment(AppSession.preview())
}

#if os(macOS)
#Preview("Zwift profiles") {
    VStack {
        ZwiftFolderCard(state: .synced(URL(fileURLWithPath: "/Users/sam/Documents/Zwift/Workouts/123456"), count: 4, at: .now),
                        profiles: ["123456", "987654"], profile: nil, sync: {})
        ZwiftFolderCard(state: .synced(URL(fileURLWithPath: "/Users/sam/Documents/Zwift/Workouts/987654"), count: 4, at: .now),
                        profiles: ["123456", "987654"], profile: "987654", sync: {})
    }
    .padding()
    .background(Theme.background)
}
#endif
