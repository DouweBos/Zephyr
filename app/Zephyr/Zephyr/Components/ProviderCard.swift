// Components/ProviderCard.swift
// Zephyr
//
// One service on the Connections screen: status, Connect or Disconnect, what it does and, for a calendar
// (intervals.icu), the rider's opt-in to keep the plan on it.

import SwiftUI
import ZephyrKit

struct ProviderCard: View {
    let provider: ProviderConnection
    let isConnecting: Bool
    let lastDelivery: Date?
    /// Nil hides the toggle: the provider has no calendar, or isn't connected.
    var pushesPlan: Binding<Bool>?
    var lastCalendarSync: Date?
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
            capabilities
            if let pushesPlan { calendarToggle(pushesPlan) }
            if let lastDelivery {
                Text("Workouts sent \(lastDelivery.formatted(.relative(presentation: .named)))")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
        }
        .card()
        .accessibilityElement(children: .contain)
    }

    private var capabilities: some View {
        // Wraps at large type rather than running off the card.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Spacing.sm) { chips }
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) { chips }
        }
    }

    private var chips: some View {
        ForEach(provider.capabilities.sorted { $0.rawValue < $1.rawValue }, id: \.self) { capability in
            Text(capability.title)
                .font(.caption.weight(.medium))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(Theme.subtleFill, in: Capsule())
        }
    }

    private func calendarToggle(_ isOn: Binding<Bool>) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Toggle("Keep my plan on the \(provider.providerID.name) calendar", isOn: isOn)
                .font(.subheadline)
                .toggleStyle(.switch)
                .tint(Theme.accent)
            Text(calendarDetail(isOn.wrappedValue))
                .font(.caption)
                .foregroundStyle(Theme.textSecondary)
        }
        .padding(.top, Theme.Spacing.xs)
    }

    private func calendarDetail(_ isOn: Bool) -> String {
        guard isOn else { return "Your rides still upload. Turn it on to see the coming week's workouts there." }
        let kept = "The next 7 days, kept up to date whenever your plan changes, on any device."
        guard let lastCalendarSync else { return kept }
        return "\(kept) Updated \(lastCalendarSync.formatted(.relative(presentation: .named)))."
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

#Preview("intervals.icu") {
    @Previewable @State var pushes = true
    ScrollView {
        VStack(spacing: Theme.Spacing.lg) {
            ProviderCard(provider: PreviewConnection(.intervals, connected: false), isConnecting: false, lastDelivery: nil,
                         connect: {}, disconnect: {})
            ProviderCard(provider: PreviewConnection(.intervals, connected: false), isConnecting: true, lastDelivery: nil,
                         connect: {}, disconnect: {})
            ProviderCard(provider: PreviewConnection(.intervals), isConnecting: false, lastDelivery: nil,
                         pushesPlan: .constant(false), connect: {}, disconnect: {})
            ProviderCard(provider: PreviewConnection(.intervals), isConnecting: false, lastDelivery: nil,
                         pushesPlan: $pushes, lastCalendarSync: .now.addingTimeInterval(-120), connect: {}, disconnect: {})
        }
        .padding()
    }
    .background(Theme.background)
}
