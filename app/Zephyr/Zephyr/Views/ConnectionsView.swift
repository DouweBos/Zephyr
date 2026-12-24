// Views/ConnectionsView.swift
// Zephyr
//
// Strava, Garmin and Zwift: connect each through the Worker's OAuth, import rides and send the coming week.

import AuthenticationServices
import SwiftUI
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
                                 lastDelivery: connections.lastDelivery[provider.providerID],
                                 connect: { connect(provider.providerID) },
                                 disconnect: { Task { await connections.disconnect(provider.providerID) } })
                }
                #if os(macOS)
                ZwiftFolderCard(state: connections.zwiftFolder) { connections.syncZwiftFolder() }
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
    }

    private var actions: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Button { app.perform(.importActivities) } label: {
                    Label(connections.isImporting ? "Importing" : "Import rides", systemImage: "arrow.down.circle")
                }
                .disabled(connections.isImporting)
                Button { app.perform(.sendWorkouts) } label: {
                    Label("Send the next 7 days", systemImage: "paperplane")
                }
            }
            .buttonStyle(.bordered)
            if let lastImport = connections.lastImport {
                Text("Last import \(lastImport.formatted(.relative(presentation: .named)))")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
    }

    private func connect(_ id: ProviderID) {
        connecting = id
        Task {
            defer { connecting = nil }
            guard let url = await connections.authorizationURL(for: id) else { return report() }
            // The mock hands back its callback directly; real providers go through the browser.
            if url.scheme == "zephyr" {
                await connections.handleCallback(url)
            } else if let callback = try? await webAuth.authenticate(using: url, callbackURLScheme: "zephyr",
                                                                         preferredBrowserSession: .shared) {
                await connections.handleCallback(callback)
            }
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

private struct ProviderCard: View {
    let provider: ProviderConnection
    let isConnecting: Bool
    let lastDelivery: Date?
    let connect: () -> Void
    let disconnect: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(alignment: .top, spacing: Theme.Spacing.md) {
                Image(systemName: provider.providerID.symbol)
                    .font(.title3)
                    .foregroundStyle(Theme.accent)
                    .frame(width: 40, height: 40)
                    .background(Theme.accentFill, in: RoundedRectangle(cornerRadius: Theme.Radius.tile))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(provider.providerID.name).font(.cardTitle)
                    Text(statusText).font(.subheadline).foregroundStyle(statusColor)
                }
                Spacer()
                button
            }
            Text(provider.providerID.blurb).font(.subheadline).foregroundStyle(Theme.textSecondary)
            HStack(spacing: Theme.Spacing.sm) {
                ForEach(provider.capabilities.sorted { $0.rawValue < $1.rawValue }, id: \.self) { capability in
                    Text(capability.title)
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Theme.subtleFill, in: Capsule())
                }
            }
            if let lastDelivery {
                Text("Workouts sent \(lastDelivery.formatted(.relative(presentation: .named)))")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .card()
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var button: some View {
        if isConnecting {
            ProgressView().controlSize(.small)
        } else if provider.status.isConnected {
            Button("Disconnect", role: .destructive, action: disconnect)
                .buttonStyle(.bordered)
                .accessibilityLabel("Disconnect \(provider.providerID.name)")
        } else {
            Button("Connect", action: connect)
                .buttonStyle(.borderedProminent)
                .accessibilityLabel("Connect \(provider.providerID.name)")
        }
    }

    private var statusText: String {
        switch provider.status {
        case .connected(let athlete, _): athlete.map { "Connected as \($0)" } ?? "Connected"
        case .connecting: "Connecting"
        case .disconnected: "Not connected"
        case .needsAttention(let reason): reason
        case .unavailable(let reason): reason
        }
    }

    private var statusColor: Color {
        switch provider.status {
        case .connected: Theme.success
        case .needsAttention: Theme.warning
        case .unavailable: Theme.danger
        default: Theme.textSecondary
        }
    }
}

#if os(macOS)
private struct ZwiftFolderCard: View {
    let state: ConnectionsStore.ZwiftFolderState
    let sync: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Label("Zwift workouts folder", systemImage: "folder").font(.cardTitle)
                Spacer()
                Button("Sync now", action: sync).buttonStyle(.bordered)
            }
            Text(detail).font(.subheadline).foregroundStyle(Theme.textSecondary)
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
