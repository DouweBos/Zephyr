// Views/Assistant/AssistantTabStrip.swift
// Zephyr
//
// The assistant's chats as tabs along the panel's top, with history and New Chat at the end.

#if os(macOS)
import SwiftUI

struct AssistantTabStrip: View {
    @Environment(AppSession.self) private var app
    @State private var showsHistory = false

    private var tabs: AssistantTabs { app.assistant.tabs }

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: Theme.Spacing.xs) {
                    ForEach(tabs.conversations) { chat in
                        AssistantTabChip(chat: chat, active: chat.id == tabs.activeID,
                                         select: { tabs.select(chat.id) }, close: { tabs.close(chat.id) })
                    }
                }
            }
            Button("Chat History", systemImage: "clock.arrow.circlepath") { showsHistory.toggle() }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("Chat history")
                .popover(isPresented: $showsHistory, arrowEdge: .bottom) { AssistantHistoryList(isPresented: $showsHistory) }
            Button("New Chat", systemImage: "plus") { tabs.newTab().requestComposerFocus() }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .help("New chat")
        }
        .padding(.horizontal, Theme.Spacing.sm)
        .padding(.vertical, 6)
    }
}

private struct AssistantTabChip: View {
    let chat: AssistantViewModel
    let active: Bool
    let select: () -> Void
    let close: () -> Void
    @State private var hovering = false

    var body: some View {
        HStack(spacing: 6) {
            Button(action: select) {
                HStack(spacing: 6) {
                    Circle().fill(dot).frame(width: 7, height: 7).accessibilityHidden(true)
                    Text(chat.title).lineLimit(1)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Chat: \(chat.title)")
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 9, weight: .semibold))
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.textSecondary)
            .help("Close chat")
            .accessibilityLabel("Close \(chat.title)")
        }
        .font(.callout)
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .frame(maxWidth: 220)
        .background(active ? Theme.selectionFill : hovering ? Theme.subtleFill : .clear, in: RoundedRectangle(cornerRadius: Theme.Radius.tile))
        .foregroundStyle(active ? Theme.textPrimary : Theme.textSecondary)
        .onHover { hovering = $0 }
    }

    /// Running reads in the accent, a problem as danger, idle as a quiet dot.
    private var dot: Color {
        if chat.isRunning { return Theme.accent }
        if chat.issue != nil { return Theme.danger }
        return Theme.textSecondary.opacity(0.4)
    }
}

/// Saved chats, newest first, searchable; picking one reopens it, resuming its Claude session.
struct AssistantHistoryList: View {
    @Environment(AppSession.self) private var app
    @Binding var isPresented: Bool
    @State private var query = ""

    private var tabs: AssistantTabs { app.assistant.tabs }
    private var shown: [AssistantChatSummary] { query.isEmpty ? tabs.history : tabs.history.filter { $0.matches(query) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            TextField("Search chats", text: $query)
                .textFieldStyle(.roundedBorder)
                .padding(Theme.Spacing.sm)
            Divider()
            if shown.isEmpty {
                Text(tabs.history.isEmpty ? "No chats yet." : "No chats match.")
                    .foregroundStyle(Theme.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 80)
            } else {
                List(shown) { summary in
                    HStack {
                        Button {
                            tabs.open(summary.id)
                            isPresented = false
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(summary.title).lineLimit(1).foregroundStyle(Theme.textPrimary)
                                Text(summary.updated, format: .relative(presentation: .named))
                                    .font(.caption).foregroundStyle(Theme.textSecondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Open \(summary.title)")
                        Button("Delete", systemImage: "trash", role: .destructive) { tabs.delete(summary.id) }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .help("Delete chat")
                    }
                }
                .listStyle(.plain)
            }
        }
        .frame(width: 300, height: 360)
    }
}

#Preview("Assistant tabs") {
    let app = AppSession.preview()
    AssistantTabStrip()
        .environment(app)
        .frame(width: 400)
        .background(Theme.background)
}
#endif
