// Components/AskClaudeButton.swift
// Zephyr
//
// "Ask Claude" on a screen's item: opens the docked assistant with the item mentioned. The Mac only; the iPhone has
// no assistant, so the button isn't there.

import SwiftUI
import ZephyrKit

struct AskClaudeButton: View {
    @Environment(AppSession.self) private var app
    let link: ZephyrLink
    var question: String?
    var title = "Ask Claude"
    /// Runs first, e.g. closing the ride summary so the panel can show.
    var before: () -> Void = {}

    var body: some View {
        #if os(macOS)
        if app.isSignedIn {
            Button {
                before()
                app.askAssistant(about: link, question: question)
            } label: {
                Label(title, systemImage: "sparkles")
            }
            .help("Ask Claude about this in the assistant")
        }
        #endif
    }
}

#Preview("Ask Claude") {
    AskClaudeButton(link: .screen("progress"))
        .padding()
        .environment(AppSession.preview())
}
