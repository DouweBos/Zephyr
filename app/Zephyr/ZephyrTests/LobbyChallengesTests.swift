import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// The lobby's community challenges: the server's week with the rider's progress, the seeded week offline, joining.
@MainActor
struct LobbyChallengesTests {
    struct Offline: Error {}

    @Test func theChallengesComeFromTheServerAndStayThroughAFailedRefresh() async {
        let store = WorldChallengesStore()
        #expect(store.state == .loading)
        #expect(store.challenges.isEmpty)
        await store.refresh { .preview }
        #expect(store.challenges.map(\.kind) == [.distance, .route, .climb])
        #expect(store.challenges.first?.rider?.value == 312.4)
        await store.refresh { throw Offline() }
        #expect(store.state == .loaded(.preview))
    }

    @Test func offlineTheSeededWeekShowsWithoutProgress() async {
        let store = WorldChallengesStore()
        let now = Date(timeIntervalSince1970: 1_798_722_000)
        await store.refresh(now: now) { throw Offline() }
        #expect(store.isOffline)
        #expect(store.challenges == WorldChallenges.seeded(at: 1_798_722_000).challenges)
        #expect(store.challenges.allSatisfy { $0.rider == nil })
        #expect(store.challenges.first?.title == "Year's End 500")
    }

    @Test func joiningTakesTheServersNewCount() async {
        let store = WorldChallengesStore()
        await store.refresh { .preview }
        var joined = WorldChallenges.preview
        joined.challenges[2].rider?.joined = true
        joined.challenges[2].participants += 1
        #expect(await store.join(joined.challenges[2].id) { _ in joined })
        #expect(store.challenges[2].rider?.joined == true)
        #expect(!(await store.join("nope") { _ in throw Offline() }))
        #expect(store.challenges[2].participants == joined.challenges[2].participants)
    }

    @Test func aCardSaysProgressRidersAndDaysLeft() throws {
        let now = Date(timeIntervalSince1970: 1_798_722_000)
        let yearEnd = WorldChallenges.preview.challenges[0]
        #expect(ChallengeCard.label(yearEnd) == "YEAR'S END")
        #expect(ChallengeCard.progressText(yearEnd, value: 312.4) == "312 of 500 km")
        #expect(ChallengeCard.people(yearEnd, now: now).hasSuffix("riders · Last day"))
        let climb = WorldChallenges.preview.challenges[2]
        #expect(ChallengeCard.progressText(climb, value: 0) == "0 of 1 ascent")
        #expect(ChallengeCard.people(climb, now: Date(timeIntervalSince1970: 1_798_761_600)).hasSuffix("3 days left"))
    }
}
