// Views/Assistant/ClaudeAccountsSection.swift
// Zephyr
//
// Settings › Claude: the rider's own Claude logins, which one runs the assistant, and adding, renaming and removing
// them. There is no row for the Mac's own Claude login: Zephyr never uses it.

#if os(macOS)
import SwiftUI
import ZephyrKit

struct ClaudeAccountsSection: View {
    @Environment(AppSession.self) private var app
    @State private var renaming: ClaudeAccount?
    @State private var newLabel = ""
    @State private var removing: ClaudeAccount?

    private var claude: AssistantController { app.assistant }

    var body: some View {
        Section {
            if claude.accounts.isEmpty {
                Text("No Claude account yet. Add one to ask Claude about your plan, rides and form.")
                    .foregroundStyle(Theme.textSecondary)
            }
            ForEach(claude.accounts) { account in
                ClaudeAccountRow(account: account, active: account.id == claude.activeAccount?.id) {
                    claude.setActive(account)
                } menu: {
                    Button("Rename") {
                        newLabel = account.label
                        renaming = account
                    }
                    Button("Sign In Again") { claude.reauthenticate(account, from: .settings) }
                    Divider()
                    Button("Remove", role: .destructive) { removing = account }
                }
            }
            HStack {
                if let error = claude.cliError {
                    Label(error, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(Theme.danger)
                }
                Spacer()
                Menu("Add Claude Account") {
                    Button("Claude Subscription (Pro, Max, Team)") { claude.beginAddAccount(from: .settings) }
                    Button("Anthropic Console (API billing)") { claude.beginAddAccount(console: true, from: .settings) }
                } primaryAction: {
                    claude.beginAddAccount(from: .settings)
                }
                .fixedSize()
                .disabled(!claude.canAddAccount)
            }
        } header: {
            Text("Claude")
        } footer: {
            Text(footer).font(.caption).foregroundStyle(Theme.textSecondary)
        }
        .alert("Rename Account", isPresented: Binding { renaming != nil } set: { if !$0 { renaming = nil } }) {
            TextField("Name", text: $newLabel)
            Button("Rename") { if let renaming { claude.rename(renaming, to: newLabel) } }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Remove \(removing?.displayName ?? "this account")?",
                            isPresented: Binding { removing != nil } set: { if !$0 { removing = nil } }, titleVisibility: .visible) {
            Button("Sign Out and Remove", role: .destructive) {
                guard let account = removing else { return }
                Task { await claude.remove(account) }
            }
        } message: {
            Text("Zephyr signs this account out of the Claude CLI and deletes its folder and chats on this Mac.")
        }
        .claudeLoginSheet(from: .settings)
        .onAppear(perform: claude.reloadAccounts)
        .task { await claude.loadVersion() }
    }

    private var footer: String {
        var text = "The assistant runs the Claude CLI bundled with Zephyr as the account ticked here, never the Claude login already "
            + "on this Mac. Each rider has their own accounts and chats."
        if let version = claude.cliVersion { text += " Claude CLI \(version)." }
        return text
    }
}

struct ClaudeAccountRow<MenuContent: View>: View {
    let account: ClaudeAccount
    let active: Bool
    let onSelect: () -> Void
    @ViewBuilder var menu: MenuContent

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            Text(account.initials)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.accent)
                .frame(width: 30, height: 30)
                .background(Theme.accentFill, in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: Theme.Spacing.sm) {
                    Text(account.displayName).font(.rowTitle).foregroundStyle(Theme.textPrimary)
                    if account.needsReauth { badge("Sign in again", symbol: "exclamationmark.triangle", color: Theme.warning) }
                    if account.rateLimited { badge("Limit reached", symbol: "hourglass", color: Theme.textSecondary) }
                }
                let detail = [account.label.isEmpty ? nil : account.email, account.planDescription].compactMap { $0 }
                if !detail.isEmpty {
                    Text(detail.joined(separator: " · ")).font(.caption).foregroundStyle(Theme.textSecondary)
                }
            }
            Spacer()
            if active {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent).accessibilityLabel("Runs the assistant")
            } else {
                Button("Use", action: onSelect).controlSize(.small).accessibilityLabel("Use \(account.displayName)")
            }
            Menu { menu } label: { Image(systemName: "ellipsis") }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .accessibilityLabel("More for \(account.displayName)")
        }
        .padding(.vertical, 2)
    }

    private func badge(_ title: String, symbol: String, color: Color) -> some View {
        Label(title, systemImage: symbol)
            .font(.caption2.weight(.medium))
            .foregroundStyle(color)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.12), in: Capsule())
    }
}

#Preview("Claude accounts") {
    Form { ClaudeAccountsSection() }
        .formStyle(.grouped)
        .environment(AppSession.preview())
        .frame(width: 560, height: 320)
}

#Preview("Claude accounts, none") {
    Form { ClaudeAccountsSection() }
        .formStyle(.grouped)
        .environment(AppSession.preview(claudeAccount: false))
        .frame(width: 560, height: 260)
}
#endif
