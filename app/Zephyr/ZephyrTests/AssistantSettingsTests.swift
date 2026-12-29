import AppKit
import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// Settings › Claude in the mock: the rider's own accounts, never the CLI; rendered to `build/snapshots/assistant/`.
@MainActor
struct AssistantSettingsTests {
    @Test func theClaudeSectionListsTheRidersAccounts() throws {
        let app = AppSession.mock()
        #expect(app.assistant.isMock && app.assistant.cli == nil)
        #expect(app.assistant.accounts.map(\.id) == [AssistantController.fixtureAccount.id])
        #expect(app.assistant.activeAccount?.email == "rider@example.com")
        let view = Form { ClaudeAccountsSection() }.formStyle(.grouped).environment(app)
        try AssistantSnapshot.render(view, name: "claude-accounts", size: CGSize(width: 560, height: 300))
    }

    @Test func theMockAddsAFixtureAccountWithoutTheCLI() {
        let app = AppSession.mock(claudeAccount: false)
        #expect(!app.assistant.hasAccount && app.assistant.canAddAccount)
        app.assistant.beginAddAccount(from: .settings)
        #expect(app.assistant.login == nil)
        #expect(app.assistant.accounts.count == 1 && app.assistant.hasAccount)
    }
}

/// Renders a view in a window-less host for the assistant's proofs.
@MainActor
enum AssistantSnapshot {
    static func render(_ view: some View, name: String, size: CGSize, appearance: NSAppearance.Name = .aqua) throws {
        let host = NSHostingView(rootView: view)
        host.appearance = NSAppearance(named: appearance)
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now.addingTimeInterval(0.4))
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try SnapshotWriter.save(try #require(bitmap.cgImage), name: name, in: "assistant")
    }
}
