// Views/Assistant/AssistantComposer.swift
// Zephyr
//
// Where the rider writes: follow-up chips above an empty composer (Tab takes the first), the `/` menu while a command
// is typed, Return to send and Stop while Claude answers.

#if os(macOS)
import SwiftUI
import ZephyrKit

struct AssistantComposer: View {
    @Environment(AppSession.self) private var app
    @Bindable var chat: AssistantViewModel
    @FocusState private var focused: Bool

    private var commands: [AssistantSlashCommand] { AssistantSlashCommands.suggestions(for: chat.draft) }
    /// The `@query` being typed at the end of the draft, where the caret sits while typing.
    private var mentionQuery: (range: NSRange, query: String)? {
        AssistantMentions.query(in: chat.draft, caret: (chat.draft as NSString).length, excluding: chat.draftMentions.map(\.token))
    }
    private var mentionCandidates: [AssistantMention] {
        mentionQuery.map { AssistantMentionSearch.candidates(for: $0.query, in: app) } ?? []
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            if mentionQuery != nil {
                MentionPicker(candidates: mentionCandidates) { pickMention($0) }
            } else if !commands.isEmpty {
                SlashCommandMenu(commands: commands) { command in
                    chat.draft = "/\(command.name)" + (command.argumentHint.isEmpty ? "" : " ")
                    focused = true
                }
            }
            if chat.draft.isEmpty, !chat.followUps.isEmpty, !chat.isRunning {
                FollowUpChips(suggestions: chat.followUps) { chat.acceptFollowUp($0) }
            }
            if !chat.queued.isEmpty {
                ForEach(Array(chat.queued.enumerated()), id: \.offset) { index, text in
                    HStack {
                        Image(systemName: "clock").accessibilityHidden(true)
                        Text(text).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        Button("Remove", systemImage: "xmark") { chat.removeQueued(at: index) }
                            .labelStyle(.iconOnly).buttonStyle(.borderless)
                    }
                    .font(.caption).foregroundStyle(Theme.textSecondary)
                }
            }
            HStack(alignment: .bottom, spacing: Theme.Spacing.sm) {
                TextField("Ask about your training", text: $chat.draft, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...8)
                    .focused($focused)
                    .onSubmit { submit() }
                    .onKeyPress(.tab) {
                        if let first = mentionCandidates.first, mentionQuery != nil { pickMention(first); return .handled }
                        return chat.acceptFollowUp() ? .handled : .ignored
                    }
                    .accessibilityLabel("Message to Claude")
                if chat.isRunning {
                    Button("Stop", systemImage: "stop.circle.fill") { chat.stop() }
                        .labelStyle(.iconOnly).buttonStyle(.borderless).font(.title2)
                        .foregroundStyle(Theme.textSecondary)
                        .help("Stop")
                } else {
                    Button("Send", systemImage: "arrow.up.circle.fill") { chat.sendDraft() }
                        .labelStyle(.iconOnly).buttonStyle(.borderless).font(.title2)
                        .foregroundStyle(chat.draft.isEmpty ? Theme.textSecondary : Theme.accent)
                        .disabled(chat.draft.trimmingCharacters(in: .whitespaces).isEmpty)
                        .keyboardShortcut(.return, modifiers: .command)
                        .help("Send")
                }
            }
            .padding(Theme.Spacing.md)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.card))
            .overlay(RoundedRectangle(cornerRadius: Theme.Radius.card).strokeBorder(focused ? Theme.accent.opacity(0.5) : Theme.border,
                                                                                  lineWidth: focused ? 1 : 0.5))
            Text(footnote).font(.caption2).foregroundStyle(Theme.textSecondary)
        }
        .padding(Theme.Spacing.md)
        .onChange(of: chat.composerFocusRequest, initial: true) { focused = true }
    }

    /// Return picks the first mention while the picker is open, else sends.
    private func submit() {
        if mentionQuery != nil, let first = mentionCandidates.first { return pickMention(first) }
        chat.sendDraft()
    }

    private func pickMention(_ mention: AssistantMention) {
        guard let range = mentionQuery?.range else { return }
        chat.insertMention(mention, replacing: range)
        focused = true
    }

    private var footnote: String {
        let account = app.assistant.activeAccount?.displayName ?? "No Claude account"
        return "\(account) · \(app.assistant.model.capitalized)"
    }
}

/// The `/` commands matching what's typed.
struct SlashCommandMenu: View {
    let commands: [AssistantSlashCommand]
    let pick: (AssistantSlashCommand) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(commands) { command in
                Button { pick(command) } label: {
                    HStack(spacing: Theme.Spacing.sm) {
                        Image(systemName: command.symbol).frame(width: 18).foregroundStyle(Theme.accent).accessibilityHidden(true)
                        Text("/\(command.name)").font(.callout.weight(.medium)).foregroundStyle(Theme.textPrimary)
                        if !command.argumentHint.isEmpty {
                            Text(command.argumentHint).font(.caption).foregroundStyle(Theme.textSecondary)
                        }
                        Spacer(minLength: Theme.Spacing.sm)
                        Text(command.description).font(.caption).foregroundStyle(Theme.textSecondary).lineLimit(1)
                    }
                    .padding(.horizontal, Theme.Spacing.md)
                    .padding(.vertical, 6)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("/\(command.name): \(command.description)")
            }
        }
        .padding(.vertical, Theme.Spacing.xs)
        .background(Theme.surfaceRaised, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.row).strokeBorder(Theme.border, lineWidth: 0.5))
    }
}

/// Replies the rider might send next; picking one fills the composer, never sends.
struct FollowUpChips: View {
    let suggestions: [String]
    let pick: (String) -> Void

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: Theme.Spacing.xs) { chips }
            VStack(alignment: .leading, spacing: Theme.Spacing.xs) { chips }
        }
    }

    private var chips: some View {
        ForEach(suggestions, id: \.self) { suggestion in
            Button(suggestion) { pick(suggestion) }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(Theme.accent)
                .padding(.horizontal, Theme.Spacing.sm)
                .padding(.vertical, 4)
                .background(Theme.accentFill, in: Capsule())
                .accessibilityLabel("Reply: \(suggestion)")
        }
    }
}

#Preview("Slash commands") {
    SlashCommandMenu(commands: AssistantSlashCommands.suggestions(for: "/")) { _ in }
        .frame(width: 380)
        .padding()
        .background(Theme.background)
}

#Preview("Assistant composer") {
    let app = AssistantPreview.session()
    AssistantComposer(chat: app.assistant.tabs.active)
        .environment(app)
        .frame(width: 400)
        .background(Theme.background)
}
#endif
