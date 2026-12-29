import AppKit
import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// Signing in with a plan here and another in the account: Zephyr asks which to keep instead of merging.
@MainActor
struct PlanChoiceAppTests {
    private func signedIn(remote: (TrainingPlan) -> TrainingPlan) async throws -> (AppSession, PlanTransport) {
        let transport = PlanTransport()
        let app = AppSession.mock(signedIn: true, transport: transport)
        var account = remote(app.training.plan)
        account.updatedAt = .now.addingTimeInterval(-3_600)
        transport.remote = [try SyncRecord(kind: .plan, id: account.id, updatedAt: .now.addingTimeInterval(-3_600),
                                           payload: JSONValue(encoding: account))]
        transport.accountPlan = account
        await app.account.load()
        return (app, transport)
    }

    private func shorter(_ plan: TrainingPlan) -> TrainingPlan {
        var plan = plan
        plan.weeks = Array(plan.weeks.prefix(1))
        return plan
    }

    @Test func aPlanHereAndAnotherInTheAccountAsksWhichToKeep() async throws {
        let (app, transport) = try await signedIn(remote: shorter)
        let account = try #require(transport.accountPlan)
        let local = app.training.plan
        await app.account.sync(app.training)
        let choice = try #require(app.account.planChoice)
        #expect(choice.local == local && choice.remote.weeks == account.weeks)
        #expect(transport.pushes == 0, "nothing goes up until the rider answers")
        #expect(app.training.plan == local, "nothing is merged meanwhile")

        await app.account.choosePlan(keepThisDevice: false, store: app.training)
        #expect(app.account.planChoice == nil)
        #expect(app.training.plan.weeks == account.weeks)
        #expect(!transport.pushedIDs.contains(local.id), "the account's plan isn't overwritten")
    }

    @Test func keepingThisDevicesPlanSendsItUpAndDoesNotAskAgain() async throws {
        let (app, transport) = try await signedIn(remote: shorter)
        let local = app.training.plan
        await app.account.sync(app.training)
        #expect(app.account.planChoice != nil)
        await app.account.choosePlan(keepThisDevice: true, store: app.training)
        #expect(app.training.plan.weeks == local.weeks)
        #expect(transport.pushedIDs.contains(local.id))
        await app.account.sync(app.training)
        #expect(app.account.planChoice == nil)
    }

    @Test func theSamePlanInTheAccountSyncsWithoutAsking() async throws {
        let (app, transport) = try await signedIn(remote: { $0 })
        await app.account.sync(app.training)
        #expect(app.account.planChoice == nil)
        #expect(transport.pulls > 0)
    }

    @Test func theCardRenders() throws {
        let app = AppSession.preview()
        let choice = PlanChoice(local: app.training.plan, remote: shorter(app.training.plan))
        for scheme in [ColorScheme.light, .dark] {
            try BatchSnapshots.render(PlanChoiceCard(choice: choice, keepThisDevice: {}, useAccount: {}),
                                      name: "plan-choice-\(scheme == .light ? "light" : "dark")", size: CGSize(width: 460, height: 380),
                                      scheme: scheme)
        }
    }
}

/// The Worker's sync with a plan already in the account.
final class PlanTransport: HTTPTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var stored: [SyncRecord] = []
    private var pushed: [[String]] = []
    private var pulled = 0
    /// The plan the account holds, as the test set it.
    var accountPlan: TrainingPlan?

    var remote: [SyncRecord] {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
    var pushes: Int { lock.withLock { pushed.count } }
    var pulls: Int { lock.withLock { pulled } }
    var pushedIDs: [String] { lock.withLock { pushed.flatMap(\.self) } }

    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        guard let url = request.url, url.path.hasSuffix("/api/sync") else { throw URLError(.notConnectedToInternet) }
        let body: Data
        if request.httpMethod == "PUT" {
            struct Push: Decodable { var records: [SyncRecord] }
            let records = try JSONDecoder.zephyr.decode(Push.self, from: request.httpBody ?? Data()).records
            lock.withLock { pushed.append(records.map(\.id)) }
            body = try JSONSerialization.data(withJSONObject: ["accepted": records.count])
        } else {
            struct Pull: Encodable { var records: [SyncRecord]; var now: Double }
            lock.withLock { pulled += 1 }
            body = try JSONEncoder.zephyr.encode(Pull(records: remote, now: Date.now.timeIntervalSince1970 * 1000))
        }
        return (body, HTTPURLResponse(url: url, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

/// Renders onboarding, riders, calendar and connections views to `build/snapshots/onboarding/`.
@MainActor
enum BatchSnapshots {
    static func render(_ view: some View, name: String, size: CGSize, scheme: ColorScheme = .light) throws {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).background(Theme.background)
            .environment(\.colorScheme, scheme))
        host.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        host.frame = CGRect(origin: .zero, size: size)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now.addingTimeInterval(0.4))
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try SnapshotWriter.save(try #require(bitmap.cgImage), name: name, in: "onboarding")
    }
}
