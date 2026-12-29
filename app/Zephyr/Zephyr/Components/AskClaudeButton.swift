// Components/AskClaudeButton.swift
// Zephyr
//
// "Ask Claude" on a screen's item: opens the assistant with the item mentioned, docked on the Mac and as a sheet
// through the Mac on the iPhone.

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
        if app.isSignedIn {
            Button {
                before()
                app.askAssistant(about: link, question: question)
            } label: {
                Label(title, systemImage: "sparkles")
            }
            .help("Ask Claude about this in the assistant")
        }
    }
}

#Preview("Ask Claude") {
    AskClaudeButton(link: .screen("progress"))
        .padding()
        .environment(AppSession.preview())
}
