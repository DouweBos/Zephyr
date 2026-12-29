// Views/Assistant/AssistantPanel.swift
// Zephyr
//
// The assistant docked beside every screen: its chats as tabs, the transcript, follow-ups and the composer. Links in
// answers open the screen they name, and the panel stays put while the rider moves around.

#if os(macOS)
import SwiftUI
import ZephyrKit

struct AssistantPanel: View {
    @Environment(AppSession.self) private var app

    private var claude: AssistantController { app.assistant }

    var body: some View {
        VStack(spacing: 0) {
            AssistantTabStrip()
            Divider()
            AssistantChatView(chat: claude.tabs.active)
                .id(claude.tabs.activeID)
        }
        .background(Theme.background)
        .environment(\.openURL, OpenURLAction { url in
            guard let link = ZephyrLink(url: url) else { return .systemAction }
            app.open(link)
            return .handled
        })
        .claudeLoginSheet(from: .panel)
    }
}

/// One chat: what went wrong (if anything), the transcript, then the composer.
struct AssistantChatView: View {
    @Environment(AppSession.self) private var app
    let chat: AssistantViewModel

    var body: some View {
        VStack(spacing: 0) {
            if let issue = chat.issue {
                AssistantIssueBanner(issue: issue, dismiss: chat.dismissIssue)
                    .padding(Theme.Spacing.md)
            }
            if chat.isEmpty {
                AssistantGreeting(chat: chat)
            } else {
                AssistantTranscript(chat: chat)
            }
            AssistantComposer(chat: chat)
        }
    }
}

/// The banner's fix for each issue: add an account, sign in again, or just the message.
struct AssistantIssueBanner: View {
    @Environment(AppSession.self) private var app
    let issue: AssistantIssue
    let dismiss: () -> Void

    var body: some View {
        switch issue {
        case .noAccount:
            Banner(symbol: "person.crop.circle.badge.plus",
                   message: "Add a Claude account to ask about your training. Zephyr never uses the Claude login already on this Mac.",
                   actionTitle: "Add Account", action: { app.assistant.beginAddAccount(from: .panel) }, onDismiss: dismiss)
        case .missingCLI(let message):
            Banner(symbol: "shippingbox", message: message, tone: .negative, onDismiss: dismiss)
        case .reauth(let account):
            Banner(symbol: "key", message: "\(account.displayName) needs to sign in again.", tone: .negative,
                   actionTitle: "Sign In", action: { app.assistant.reauthenticate(account, from: .panel) }, onDismiss: dismiss)
        case .rateLimited:
            Banner(symbol: "hourglass", message: "This Claude account has reached its usage limit. Try again later or switch accounts in Settings.",
                   onDismiss: dismiss)
        case .failed(let message):
            Banner(symbol: "exclamationmark.triangle", message: message, tone: .negative, onDismiss: dismiss)
        }
    }
}

/// An empty chat: what Claude can do here, and a few questions to start from.
struct AssistantGreeting: View {
    let chat: AssistantViewModel

    private static let starters = [
        ("sun.horizon", "What's today's session about?"),
        ("questionmark.bubble", "Why did my plan change this week?"),
        ("bed.double", "I slept badly. What should I do today?"),
        ("bolt", "Where's my FTP heading?")
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                Image(systemName: "sparkles").font(.largeTitle).foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
                Text("Ask your coach").font(.pageTitle).foregroundStyle(Theme.textPrimary)
                Text("""
                    Claude reads your plan, rides, fitness and the library, and can change the plan for you through Zephyr's planner. \
                    Every change can be undone.
                    """)
                    .font(.callout).foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    ForEach(Self.starters, id: \.1) { symbol, question in
                        Button { chat.send(question) } label: {
                            Label(question, systemImage: symbol)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, Theme.Spacing.md)
                                .padding(.vertical, Theme.Spacing.sm)
                                .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
                                .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Theme.textPrimary)
                        .accessibilityLabel("Ask: \(question)")
                    }
                }
                Text("Type @ to mention a session, workout, ride or route, and / for commands.")
                    .font(.caption).foregroundStyle(Theme.textSecondary)
            }
            .padding(Theme.Spacing.lg)
        }
        .frame(maxHeight: .infinity)
    }
}

#Preview("Assistant panel") {
    AssistantPanel()
        .environment(AppSession.preview())
        .frame(width: 400, height: 640)
}

#Preview("Assistant panel, no account") {
    let app = AppSession.preview(claudeAccount: false)
    AssistantPanel()
        .environment(app)
        .frame(width: 400, height: 640)
}
#endif
