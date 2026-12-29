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

    @Test func aClaudeAccountBelongsToOneRiderAndIsNeverShared() throws {
        let temp = FileManager.default.temporaryDirectory.appendingPathComponent("ZephyrRiders-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: temp) }
        let sam = temp.appendingPathComponent("Riders/sam/Claude"), alex = temp.appendingPathComponent("Riders/alex/Claude")
        try ClaudeAccountStore(root: sam).upsert(AssistantController.fixtureAccount)
        let samsAssistant = AssistantController(root: AssistantController.root(for: sam), isMock: true)
        let alexsAssistant = AssistantController(root: AssistantController.root(for: alex), isMock: true)
        #expect(samsAssistant.accounts.map(\.id) == [AssistantController.fixtureAccount.id])
        #expect(alexsAssistant.accounts.isEmpty, "Alex never sees Sam's account")
        let environment = ClaudeEnvironment(root: sam)
        #expect(environment.configDirectory(for: AssistantController.fixtureAccount).path.hasPrefix(sam.path),
                "the CLI's config and keychain namespace live in the rider's own folder")
        // No rider: an empty folder of its own each time, never a Mac-wide one another rider could reach.
        let none = AssistantController.root(for: nil)
        #expect(none != AssistantController.root(for: nil) && !none.path.hasPrefix(temp.path))
        #expect(AssistantController(root: none, isMock: true).accounts.isEmpty)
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
