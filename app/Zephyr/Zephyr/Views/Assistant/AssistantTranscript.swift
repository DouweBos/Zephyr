// Views/Assistant/AssistantTranscript.swift
// Zephyr
//
// The chat's transcript: the rider's messages, Claude's answers with their links, each tool call (with Undo for a
// plan change) and a quiet footer per turn. It follows the newest line while a turn streams.

import SwiftUI
import ZephyrKit

/// Claude's answer as Markdown; `zephyr://` links open in Zephyr through the panel's open-URL action.
struct AssistantAnswer: View {
    let text: String

    var body: some View {
        Text(Self.markdown(text))
            .textSelection(.enabled)
            .foregroundStyle(Theme.textPrimary)
            .tint(Theme.accent)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    static func markdown(_ text: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}

#if os(macOS)

struct AssistantTranscript: View {
    let chat: AssistantViewModel

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: Theme.Spacing.md) {
                    ForEach(chat.items) { item in
                        TranscriptRow(item: item)
                    }
                    if chat.isRunning {
                        ProgressView().controlSize(.small).accessibilityLabel("Claude is answering")
                    }
                    Color.clear.frame(height: 1).id(Self.bottom)
                }
                .padding(Theme.Spacing.lg)
            }
            .defaultScrollAnchor(.bottom)
            .onChange(of: chat.items.count) { proxy.scrollTo(Self.bottom, anchor: .bottom) }
        }
        .frame(maxHeight: .infinity)
    }

    private static let bottom = "bottom"
}

struct TranscriptRow: View {
    let item: TranscriptItem

    var body: some View {
        switch item.kind {
        case .user(let text):
            Text(AssistantMentions.plain(text))
                .textSelection(.enabled)
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, Theme.Spacing.sm)
                .background(Theme.accentFill, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
                .frame(maxWidth: .infinity, alignment: .trailing)
                .padding(.leading, Theme.Spacing.xxl)
        case .assistant(let text):
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                AssistantAnswer(text: text)
                AssistantReferenceCards(text: text)
            }
        case .tool(let call):
            ToolCallRow(call: call)
        case .footer(let cost, let seconds):
            footer(cost: cost, seconds: seconds)
        }
    }

    @ViewBuilder private func footer(cost: Double?, seconds: Double?) -> some View {
        let parts = [seconds.map { String(format: "%.1f s", $0) }, cost.map { String(format: "$%.3f", $0) }].compactMap { $0 }
        if !parts.isEmpty {
            Text(parts.joined(separator: " · ")).font(.monoCaption).foregroundStyle(Theme.textSecondary)
        }
    }
}

/// A tool call in one line: what it did, and for a plan change its Undo; expands to the raw result.
struct ToolCallRow: View {
    @Environment(AppSession.self) private var app
    let call: ToolCallItem
    @State private var expanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: call.symbol).foregroundStyle(Theme.textSecondary).frame(width: 16).accessibilityHidden(true)
                Button { expanded.toggle() } label: {
                    Text(call.title).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).contentShape(.rect)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(call.title)
                .accessibilityHint(expanded ? "Hides the result" : "Shows the result")
                status
            }
            .font(.callout)
            .foregroundStyle(Theme.textSecondary)
            if let id = call.changeID, let change = app.assistant.changes.change(id: id) {
                AssistantChangeRow(change: change)
            }
            if expanded, let result = call.result {
                Text(result.prefix(4_000))
                    .font(.caption.monospaced())
                    .foregroundStyle(Theme.textSecondary)
                    .textSelection(.enabled)
                    .padding(Theme.Spacing.sm)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: Theme.Radius.tile))
            }
        }
    }

    @ViewBuilder private var status: some View {
        switch call.status {
        case .running: ProgressView().controlSize(.mini).accessibilityLabel("Running")
        case .done:
            if call.awaitsConfirmation {
                Image(systemName: "hand.raised").foregroundStyle(Theme.warning).accessibilityLabel("Waiting for your yes")
            } else {
                Image(systemName: "checkmark").foregroundStyle(Theme.success).accessibilityLabel("Done")
            }
        case .failed: Image(systemName: "xmark").foregroundStyle(Theme.danger).accessibilityLabel("Failed")
        }
    }
}

/// What a plan change did, with its Undo; undone changes say so.
struct AssistantChangeRow: View {
    @Environment(AppSession.self) private var app
    let change: AssistantChange
    @State private var undoing = false

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: change.isUndone ? "arrow.uturn.backward.circle" : "checkmark.circle.fill")
                .foregroundStyle(change.isUndone ? Theme.textSecondary : Theme.success)
                .accessibilityHidden(true)
            Text(change.isUndone ? "Undone: \(change.summary)" : change.summary)
                .font(.callout)
                .foregroundStyle(change.isUndone ? Theme.textSecondary : Theme.textPrimary)
                .strikethrough(change.isUndone)
                .frame(maxWidth: .infinity, alignment: .leading)
            if !change.isUndone {
                if undoing {
                    ProgressView().controlSize(.small)
                } else {
                    Button("Undo") {
                        undoing = true
                        Task {
                            try? await app.assistant.changes.undo(id: change.id)
                            undoing = false
                        }
                    }
                    .controlSize(.small)
                    .accessibilityLabel("Undo: \(change.summary)")
                }
            }
        }
        .padding(Theme.Spacing.sm)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.row).strokeBorder(Theme.border, lineWidth: 0.5))
    }
}

#Preview("Assistant transcript") {
    let app = AssistantPreview.session()
    AssistantTranscript(chat: app.assistant.tabs.active)
        .environment(app)
        .frame(width: 400, height: 600)
        .background(Theme.background)
}
#endif
