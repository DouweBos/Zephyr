// Views/Assistant/PhoneAssistantSheet.swift
// Zephyr
//
// The iPhone's assistant, run by the Mac over the companion's link: a header naming the Mac and account, the
// greeting or the transcript with its cards, follow-ups and the composer; or why the Mac can't answer.

import SwiftUI
import ZephyrKit

/// Questions an empty chat offers, on the Mac's panel and the iPhone's sheet alike.
enum AssistantStarters {
    static let all = [
        ("sun.horizon", "What's today's session about?"),
        ("questionmark.bubble", "Why did my plan change this week?"),
        ("bed.double", "I slept badly. What should I do today?"),
        ("bolt", "Where's my FTP heading?")
    ]
}

struct PhoneAssistantSheet: View {
    @Environment(AppSession.self) private var app
    let assistant: PhoneAssistant
    @State private var showsHistory = false
    @State private var openedLink: ZephyrLink?

    private var transcript: AssistantRemoteTranscript { assistant.transcript }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let header { Text(header).font(.caption).foregroundStyle(Theme.textSecondary).lineLimit(1).padding(.bottom, Theme.Spacing.xs) }
                if let unavailable {
                    Banner(symbol: "desktopcomputer", message: unavailable, tone: .caution).padding(.horizontal, Theme.Spacing.lg)
                }
                if assistant.lostMidTurn {
                    Banner(symbol: "wifi.slash", message: "Lost your Mac. The answer finishes there and is in Chat History next time.",
                           tone: .caution).padding(.horizontal, Theme.Spacing.lg)
                }
                if let issue = transcript.issue {
                    Banner(symbol: "exclamationmark.triangle", message: issue, tone: .negative).padding(.horizontal, Theme.Spacing.lg)
                }
                if transcript.items.isEmpty {
                    if transcript.canAsk { PhoneAssistantGreeting(assistant: assistant) } else { Spacer() }
                } else {
                    PhoneAssistantTranscript(assistant: assistant, open: open)
                }
                PhoneAssistantComposer(assistant: assistant)
            }
            .background(Theme.background)
            .navigationTitle(transcript.title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { app.hidePhoneAssistant() } }
                ToolbarItemGroup(placement: .primaryAction) {
                    Button { showsHistory = true } label: { Label("Chat History", systemImage: "clock.arrow.circlepath") }
                        .disabled(!assistant.hasMac)
                    Button { assistant.newChat() } label: { Label("New Chat", systemImage: "square.and.pencil") }
                }
            }
            .sheet(isPresented: $showsHistory) { PhoneAssistantHistory(assistant: assistant) }
            .sheet(item: $openedLink) { OpenedLinkSheet(link: $0) }
        }
    }

    /// "On Douwe's MacBook · rider@example.com" while the Mac's assistant is ready.
    private var header: String? {
        guard case .available(let account, _) = transcript.state else { return nil }
        return [assistant.macName.map { "On \($0)" }, account].compactMap { $0 }.joined(separator: " · ")
    }

    private var unavailable: String? {
        guard assistant.hasMac else {
            return assistant.lostMidTurn ? nil : "Your Mac runs the assistant. Open Zephyr on your Mac, on this Wi-Fi, and keep it awake."
        }
        return switch transcript.state {
        case .otherRider: "Zephyr on your Mac is open as someone else."
        case .noAccount: "Add a Claude account in Zephyr on your Mac."
        case .needsSignIn: "Your Claude account needs to sign in again on your Mac."
        case .limitReached: "This Claude account has reached its usage limit. Try again later or switch accounts on your Mac."
        case .available, nil: nil
        }
    }

    /// Sessions open where they live, behind the sheet; workouts, rides and routes open over it.
    private func open(_ link: ZephyrLink) {
        switch link {
        case .session, .screen:
            app.hidePhoneAssistant()
            app.open(link)
        case .workout, .activity, .route:
            openedLink = link
        }
    }
}

struct PhoneAssistantGreeting: View {
    let assistant: PhoneAssistant

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                Image(systemName: "sparkles").font(.largeTitle).foregroundStyle(Theme.accent).accessibilityHidden(true)
                Text("Ask your coach").font(.pageTitle).foregroundStyle(Theme.textPrimary)
                Text("Your Mac runs Claude with your plan, rides and fitness, and can change the plan through Zephyr's planner. "
                     + "Every change can be undone.")
                    .font(.callout).foregroundStyle(Theme.textSecondary).fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                    ForEach(AssistantStarters.all, id: \.1) { symbol, question in
                        Button { assistant.acceptFollowUp(question) } label: {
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
                Text("Type @ to mention a session, workout, ride or route.").font(.caption).foregroundStyle(Theme.textSecondary)
            }
            .padding(Theme.Spacing.lg)
        }
        .frame(maxHeight: .infinity)
    }
}

/// The Mac's saved chats; one opens in the sheet.
struct PhoneAssistantHistory: View {
    @Environment(\.dismiss) private var dismiss
    let assistant: PhoneAssistant

    var body: some View {
        NavigationStack {
            List(assistant.transcript.chats) { chat in
                Button {
                    assistant.open(chat)
                    dismiss()
                } label: {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(chat.title).font(.rowTitle).foregroundStyle(Theme.textPrimary).lineLimit(1)
                        Text(chat.updatedAt.formatted(.relative(presentation: .named))).font(.caption).foregroundStyle(Theme.textSecondary)
                    }
                }
                .accessibilityLabel(chat.title)
            }
            .overlay {
                if assistant.transcript.chats.isEmpty {
                    ContentUnavailableView("No chats yet", systemImage: "bubble.left.and.bubble.right",
                                           description: Text("Chats you have with Claude, here or on your Mac, show up here."))
                }
            }
            .navigationTitle("Chat History")
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
            .onAppear { assistant.refreshHistory() }
        }
    }
}

#Preview("Phone assistant") {
    let app = AppSession.preview()
    let assistant = PhoneAssistant()
    assistant.load(PhoneAssistantPreview.events(app))
    return PhoneAssistantSheet(assistant: assistant).environment(app)
}

#Preview("Phone assistant, no Mac") {
    PhoneAssistantSheet(assistant: PhoneAssistant()).environment(AppSession.preview())
}

#Preview("Phone assistant, another rider") {
    let assistant = PhoneAssistant()
    assistant.load([.state(.otherRider)])
    return PhoneAssistantSheet(assistant: assistant).environment(AppSession.preview())
}
