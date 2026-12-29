// Views/RemoteView.swift
// Zephyr
//
// The Edge Remote: turn the Mac into a Bluetooth remote host for the Garmin Edge, see its pages, set it up.

import SwiftUI
import ZephyrKit

struct RemoteView: View {
    var body: some View {
        NavigationStack {
            #if os(macOS)
            RemoteContent()
            #else
            EmptyStateView(systemImage: "applewatch.radiowaves.left.and.right", title: "Edge Remote is on the Mac",
                           subtitle: "Your Garmin Edge pairs with Zephyr for Mac to control rides, Zwift and music.")
            #endif
        }
    }
}

#if os(macOS)
private struct RemoteContent: View {
    @Environment(EdgeRemote.self) private var remote
    @AppStorage(AppleTVPage.nameKey, store: .standard) private var appleTVName = ""

    var body: some View {
        @Bindable var remote = remote
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                    Toggle(isOn: $remote.isEnabled) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Edge Remote").font(.cardTitle)
                            Text(statusText).font(.subheadline).foregroundStyle(statusColor)
                        }
                    }
                    .toggleStyle(.switch)
                    Text("Open the Zephyr app on your Edge 840 and it connects to this Mac. "
                         + "Skip intervals, pause ERG and nudge the intensity from the bars.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.textSecondary)
                }
                .card()
                SectionHeader(title: "Pages on the Edge")
                VStack(spacing: 0) {
                    ForEach(Array(remote.pages.enumerated()), id: \.offset) { index, page in
                        PageRow(page: page, isVisible: remote.state == .connected && remote.hub.visible == index)
                        if index < remote.pages.count - 1 { Divider().padding(.leading, Theme.Spacing.md) }
                    }
                }
                .panel()
                SectionHeader(title: "Setup")
                VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                    setupRow("1.circle", "Install the Edge app",
                             "Build garmin/ with the Connect IQ SDK and copy Zephyr.prg to GARMIN/APPS on the Edge.")
                    setupRow("2.circle", "Allow Bluetooth", "macOS asks the first time the remote turns on.")
                    setupRow("3.circle", "Allow Automation and Accessibility",
                             "Music, Spotify and Zwift are controlled with AppleScript; Zwift's keys need Accessibility.")
                    setupRow("4.circle", "Apple TV (optional)", "Install pyatv (pipx install pyatv), pair with atvremote, then name it here.")
                    TextField("Apple TV name", text: $appleTVName)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 280)
                }
                .card()
            }
            .padding(Theme.Spacing.lg)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .background(Theme.background)
        .navigationTitle("Edge Remote")
    }

    private var statusText: String {
        switch remote.state {
        case .off: "Off"
        case .bluetoothOff: "Bluetooth is off"
        case .unauthorized: "Bluetooth access is off for Zephyr in System Settings"
        case .advertising: "Waiting for the Edge"
        case .connected: "Edge connected"
        }
    }

    private var statusColor: Color {
        switch remote.state {
        case .connected: Theme.success
        case .bluetoothOff, .unauthorized: Theme.warning
        default: Theme.textSecondary
        }
    }

    private func setupRow(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: Theme.Spacing.md) {
            Image(systemName: symbol).foregroundStyle(Theme.accent).font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.rowTitle)
                Text(detail).font(.caption).foregroundStyle(Theme.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

private struct PageRow: View {
    let page: any RemotePage
    let isVisible: Bool

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(page.title).font(.rowTitle)
                Text(page.buttons().map(\.label).filter { !$0.isEmpty }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer()
            if isVisible {
                Text("On screen").font(.caption.weight(.semibold)).foregroundStyle(Theme.success)
            }
        }
        .padding(Theme.Spacing.md)
        .accessibilityElement(children: .combine)
    }
}
#endif

#Preview("Edge remote") {
    let app = AppSession.preview()
    return RemoteView()
        .environment(app)
        #if os(macOS)
        .environment(EdgeRemote { app })
        #endif
}
