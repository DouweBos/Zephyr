// Views/Assistant/PhoneAssistantTranscript.swift
// Zephyr
//
// The iPhone's transcript as the Mac draws it: the rider's messages, answers with their cards, a line per tool call
// (the raised hand while it waits for a yes), change rows with Undo and the time footer; then follow-ups and composer.

import SwiftUI
import ZephyrKit

struct PhoneAssistantTranscript: View {
    let assistant: PhoneAssistant
    let open: (ZephyrLink) -> Void

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.Spacing.md) {
                    ForEach(assistant.transcript.items) { item in
                        PhoneAssistantRow(item: item, undo: { assistant.undo(item.id) }, open: open)
                    }
                    if assistant.transcript.isRunning {
                        ProgressView().accessibilityLabel("Claude is answering")
                    }
                    Color.clear.frame(height: 1).id(Self.bottom)
                }
                .padding(Theme.Spacing.lg)
            }
            .defaultScrollAnchor(.bottom)
            .onChange(of: assistant.transcript.items.count) { proxy.scrollTo(Self.bottom, anchor: .bottom) }
        }
        .frame(maxHeight: .infinity)
    }

    private static let bottom = "bottom"
}

struct PhoneAssistantRow: View {
    let item: AssistantRemoteItem
    let undo: () -> Void
    let open: (ZephyrLink) -> Void

    var body: some View {
        switch item.kind {
        case .user(let text):
            Text(text)
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, Theme.Spacing.sm)
                .background(Theme.accentFill, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, Theme.Spacing.xxl)
        case .assistant(let text):
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                AssistantAnswer(text: text)
                // Built from the phone's own synced data; a link it hasn't synced yet gets no card.
                AssistantReferenceCards(text: text, open: open)
            }
            .environment(\.openURL, OpenURLAction { url in
                guard let link = ZephyrLink(url: url) else { return .systemAction }
                open(link)
                return .handled
            })
        case .tool(let title, let status, let waitsForYes):
            HStack(spacing: Theme.Spacing.sm) {
                Text(title).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                toolStatus(status, waitsForYes: waitsForYes)
            }
            .font(.callout)
            .foregroundStyle(Theme.textSecondary)
            .accessibilityElement(children: .combine)
        case .change(let summary, let undone):
            change(summary, undone: undone)
        case .footer(let seconds, let cost):
            let parts = [seconds.map { String(format: "%.1f s", $0) }, cost.map { String(format: "$%.3f", $0) }].compactMap { $0 }
            if !parts.isEmpty { Text(parts.joined(separator: " · ")).font(.monoCaption).foregroundStyle(Theme.textSecondary) }
        }
    }

    @ViewBuilder private func toolStatus(_ status: AssistantRemoteItem.ToolStatus, waitsForYes: Bool) -> some View {
        switch status {
        case .running: ProgressView().controlSize(.mini).accessibilityLabel("Running")
        case .done:
            if waitsForYes {
                Image(systemName: "hand.raised").foregroundStyle(Theme.warning).accessibilityLabel("Waiting for your yes")
            } else {
                Image(systemName: "checkmark").foregroundStyle(Theme.success).accessibilityLabel("Done")
            }
        case .failed: Image(systemName: "xmark").foregroundStyle(Theme.danger).accessibilityLabel("Failed")
        }
    }

    private func change(_ summary: String, undone: Bool) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: undone ? "arrow.uturn.backward.circle" : "checkmark.circle.fill")
                .foregroundStyle(undone ? Theme.textSecondary : Theme.success)
                .accessibilityHidden(true)
            Text(undone ? "Undone: \(summary)" : summary)
                .font(.callout)
                .foregroundStyle(undone ? Theme.textSecondary : Theme.textPrimary)
                .strikethrough(undone)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !undone {
                Button("Undo", action: undo).controlSize(.small).accessibilityLabel("Undo: \(summary)")
            }
        }
        .padding(Theme.Spacing.sm)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.row).strokeBorder(Theme.border, lineWidth: 0.5))
    }
}

/// Follow-up chips, the `@` picker and the composer with Send or Stop.
struct PhoneAssistantComposer: View {
    @Environment(AppSession.self) private var app
    @Bindable var assistant: PhoneAssistant

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            if !assistant.transcript.followUps.isEmpty, assistant.transcript.canAsk {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Theme.Spacing.sm) {
                        ForEach(assistant.transcript.followUps, id: \.self) { suggestion in
                            Button(suggestion) { assistant.acceptFollowUp(suggestion) }
                                .buttonStyle(.bordered)
                                .accessibilityLabel("Ask: \(suggestion)")
                        }
                    }
                }
            }
            if let query = assistant.mentionQuery {
                MentionPicker(candidates: AssistantMentionSearch.candidates(for: query, in: app, limit: 5)) { assistant.pick($0) }
            }
            HStack(alignment: .bottom, spacing: Theme.Spacing.sm) {
                TextField("Ask Claude", text: $assistant.draft, axis: .vertical)
                    .lineLimit(1...5)
                    .textFieldStyle(.roundedBorder)
                    .disabled(!assistant.transcript.canAsk)
                    .onSubmit { assistant.sendDraft() }
                if assistant.transcript.isRunning {
                    Button { assistant.stop() } label: { Image(systemName: "stop.circle.fill").font(.title2) }
                        .accessibilityLabel("Stop")
                } else {
                    Button { assistant.sendDraft() } label: { Image(systemName: "arrow.up.circle.fill").font(.title2) }
                        .disabled(!assistant.canSend)
                        .accessibilityLabel("Send")
                }
            }
            .tint(Theme.accent)
        }
        .padding(Theme.Spacing.lg)
    }
}

/// A chat as the Mac would send it, for previews and snapshots: the answer links a session, a workout and a route.
enum PhoneAssistantPreview {
    @MainActor
    static func events(_ app: AppSession) -> [AssistantRemoteEvent] {
        let chat = UUID(uuidString: "0E6C3D5A-0000-4000-8000-000000000001")!
        let session = app.training.currentWeek?.sessions.first { $0.kind.isRide }
        let workout = WorkoutLibrary.all.first
        let answer = [session.map { "Today is [\(SessionReview.name(of: $0))](\(ZephyrLink.session(id: $0.id).url))." },
                      workout.map { "[\($0.name)](\(ZephyrLink.workout(id: $0.id).url)) would fit Thursday." },
                      "Or climb [Alpe d'Huez](zephyr://route/alpe-dhuez) at the weekend."].compactMap { $0 }.joined(separator: " ")
        return [
            .state(.available(account: "rider@example.com", model: "sonnet")),
            .chat(id: chat, title: "What's today's session about?"),
            .item(chatID: chat, AssistantRemoteItem(kind: .user("What's today's session about?"))),
            .item(chatID: chat, AssistantRemoteItem(kind: .tool(title: "Looked at today", status: .done, waitsForYes: false))),
            .item(chatID: chat, AssistantRemoteItem(kind: .tool(title: "Swapped the workout", status: .done, waitsForYes: false))),
            .item(chatID: chat, AssistantRemoteItem(kind: .change(summary: "Swapped Thursday's workout", undone: false))),
            .item(chatID: chat, AssistantRemoteItem(kind: .assistant(answer), links: ZephyrLink.extract(from: answer))),
            .item(chatID: chat, AssistantRemoteItem(kind: .footer(seconds: 4.2, cost: 0.012))),
            .turn(chatID: chat, running: false, followUps: ["Show me the session", "Find an easier workout"], issue: nil)
        ]
    }
}

#Preview("Phone assistant transcript") {
    let app = AppSession.preview()
    let assistant = PhoneAssistant()
    assistant.load(PhoneAssistantPreview.events(app))
    return PhoneAssistantTranscript(assistant: assistant) { _ in }.environment(app).background(Theme.background)
}
