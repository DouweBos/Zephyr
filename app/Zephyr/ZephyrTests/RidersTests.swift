import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

/// Several riders on one Mac: each rider's data stays theirs, switching swaps every store, signing out removes the
/// rider's data from the Mac, and an interrupted ride offers itself only to its rider.
@MainActor @Suite(.serialized)
struct RidersTests {
    private func riders(_ count: Int = 2, requested: String? = "sam", checkpoints: URL? = nil) -> Riders {
        Riders.mock(device: .mock(signedIn: true, riders: count, checkpointFolder: checkpoints), requested: requested)
    }

    private func scratch() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("riders-\(UUID().uuidString)", isDirectory: true)
    }

    @Test func severalRidersAskWhoIsRidingUnlessOneIsNamed() {
        let asked = riders(requested: nil)
        #expect(asked.showsPicker)
        #expect(asked.choices.map(\.rider.id) == ["mock-sam", "mock-alex"])
        #expect(asked.choices.first { $0.isDefault }?.rider.id == "mock-sam")
        let named = riders(requested: "alex")
        #expect(!named.showsPicker)
        #expect(named.active?.id == "mock-alex")
        #expect(!riders(1, requested: nil).showsPicker)
    }

    @Test func startAsMeWithoutAskingSkipsThePickerFromThenOn() async throws {
        let suite = "riders-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let device = SharedDevice.mock(signedIn: true, riders: 2)
        func launch() -> Riders {
            Riders(device: device, allowsSeveral: true, rosterDefaults: defaults, storage: { RiderStorage.mock($0) },
                   makeSession: { AppSession.mock(rider: $0, device: device) })
        }
        let first = launch()
        #expect(first.showsPicker)
        let alex = try #require(first.riders.first { $0.id == "mock-alex" })
        await first.choose(alex, startWithoutAsking: true)
        #expect(first.startsWithoutAsking?.id == "mock-alex")

        let next = launch()
        #expect(!next.showsPicker, "no picker from then on")
        #expect(next.active?.id == "mock-alex")

        next.askAtLaunch()
        #expect(launch().showsPicker, "Ask Who's Riding at Launch brings it back")
    }

    @Test func oneRidersDataNeverLoadsForAnother() async throws {
        let riders = riders()
        let sam = riders.session
        #expect(sam.training.profile.name == "Sam")
        await sam.setFTP(301)
        let samRides = Set(sam.training.activities.map(\.id))
        ZephyrPreferences.save(TrainerFeel(difficulty: 1, virtualShifting: true), in: sam.preferences)

        let alex = try #require(riders.riders.first { $0.id == "mock-alex" })
        #expect(await riders.switchTo(alex))
        let session = riders.session
        #expect(session.rider?.id == "mock-alex" && session.account.profile?.firstName == "Alex")
        #expect(session.training.profile.name == "Alex" && session.training.profile.ftpOverride == 262)
        #expect(Set(session.training.activities.map(\.id)).isDisjoint(with: samRides))
        #expect(ZephyrPreferences.trainerFeel(in: session.preferences) == TrainerFeel())

        await riders.choose(try #require(riders.riders.first { $0.id == "mock-sam" }))
        #expect(riders.session.training.profile.ftpOverride == 301, "Sam's change is still Sam's")
        #expect(ZephyrPreferences.trainerFeel(in: riders.session.preferences).virtualShifting)
    }

    @Test func switchingSwapsEveryRidersStoreAndKeepsTheMacs() async throws {
        let riders = riders()
        let sam = riders.session
        await riders.switchTo(try #require(riders.riders.last))
        let alex = riders.session
        #expect(sam !== alex)
        #expect(sam.training !== alex.training && sam.connections !== alex.connections && sam.account !== alex.account)
        #expect(sam.health !== alex.health && sam.importedRoutes !== alex.importedRoutes && sam.checkpoints !== alex.checkpoints)
        #expect(sam.preferences != alex.preferences)
        #expect(sam.trainer === alex.trainer && sam.catalog === alex.catalog && sam.weather === alex.weather)
        #expect(sam.shifters === alex.shifters)
        #expect(riders.device.auth.accountID == "mock-alex")
    }

    @Test func switchingWaitsForTheRideToEnd() async throws {
        let riders = riders()
        let template = try #require(WorkoutLibrary.templates(in: .threshold).first)
        riders.session.startRide(template: template)
        #expect(riders.isRiding)
        let switched = await riders.switchTo(try #require(riders.riders.last))
        #expect(!switched && riders.active?.id == "mock-sam")
        #expect(riders.session.toast == "Finish your ride before switching riders.")
    }

    @Test func addingARiderSignsThemInAndSwitchesToThem() async {
        let riders = riders(1)
        riders.addRider()
        #expect(riders.session.showsSignIn && riders.session.addingRider)
        await riders.session.account.sendEmailCode("alex@example.com")
        await riders.session.account.verifyEmailCode("424242")
        #expect(riders.riders.map(\.id) == ["mock-sam", "mock-alex"])
        #expect(riders.active?.id == "mock-alex" && riders.session.isSignedIn)
        #expect(riders.isSignedIn(riders.riders[0]), "Sam stays signed in beside Alex")
    }

    @Test func aUsernameAccountIsARiderLikeAnyOther() async throws {
        let riders = riders(1)
        riders.addRider()
        await riders.session.account.signUp(username: "newrider", password: "long-enough", email: "")
        #expect(riders.riders.map(\.id) == ["mock-sam", "mock-user-newrider"])
        #expect(riders.active?.id == "mock-user-newrider" && riders.session.isSignedIn)
        #expect(riders.active?.profile.displayName == "newrider")
        #expect(riders.isSignedIn(riders.riders[0]), "Sam stays signed in beside the new rider")
        #expect(try await riders.session.account.auth.token(for: "mock-user-newrider") == "mock-token-mock-user-newrider")
    }

    @Test func signingOutRemovesTheRidersDataFromTheMac() async throws {
        let root = scratch()
        defer { try? FileManager.default.removeItem(at: root) }
        let device = SharedDevice.mock(signedIn: true, riders: 2)
        let suite = "test.riders.\(UUID().uuidString)"
        let storage = { (rider: Rider) in
            RiderStorage(directory: root.appendingPathComponent(rider.storageKey), suiteName: "\(suite).\(rider.storageKey)")
        }
        let riders = Riders(device: device, requested: "mock-sam", allowsSeveral: true, rosterDefaults: nil, storage: storage) { rider in
            let files = rider.map(storage)
            let training = TrainingStore(store: files?.directory.map { FileLocalStore(directory: $0) } ?? MemoryLocalStore())
            return AppSession(catalog: device.catalog, training: training,
                              connections: ConnectionsStore(providers: [], training: training), weather: device.weather,
                              account: AccountStore(auth: device.auth, api: device.api, riderID: rider?.id,
                                                    followsActiveAccount: false),
                              trainer: device.trainer, isMock: true, rider: rider, preferences: files?.defaults,
                              shifters: device.shifters, placeSearch: device.placeSearch)
        }
        riders.session.training.keepLocally(Fixtures.recordedRide(on: .now))
        riders.session.training.persist()
        riders.session.preferences.set(true, forKey: ZephyrPreferences.Key.showsNameTags)
        let sam = try #require(riders.active)
        let samFolder = root.appendingPathComponent(sam.storageKey)
        #expect(FileManager.default.fileExists(atPath: samFolder.appendingPathComponent("zephyr.json").path))

        await riders.session.handle(.signOut)
        #expect(!FileManager.default.fileExists(atPath: samFolder.path))
        #expect(storage(sam).defaults.object(forKey: ZephyrPreferences.Key.showsNameTags) == nil)
        #expect(riders.riders.map(\.id) == ["mock-alex"] && riders.active?.id == "mock-alex")
        #expect(device.auth.accounts.map(\.id) == ["mock-alex"], "Alex is still signed in")
        storage(Rider(id: "mock-alex", profile: AccountProfile())).remove()
    }

    @Test func anInterruptedRideOffersItselfOnlyToItsRider() async throws {
        let folder = scratch()
        defer { try? FileManager.default.removeItem(at: folder) }
        let riders = riders(checkpoints: folder)
        let sam = riders.session
        let trainer = try #require(sam.trainer as? MockTrainer)
        trainer.connect(MockTrainer.kickr)
        sam.startZephyrRide(route: try #require(RouteLibrary.route(id: "polder-loop")))
        let ride = try #require(sam.zephyrRide)
        ride.worldLoading(.ready)
        ride.start()
        trainer.simulate(power: 200)
        let start = Date.now
        for k in 1...(75 * 20) { ride.tick(dt: 0.05, now: start.addingTimeInterval(Double(k) * 0.05)) }
        #expect(sam.checkpoints.load() != nil)
        // The app quits mid-ride, as a crash would.
        sam.zephyrRide = nil

        await riders.switchTo(try #require(riders.riders.last))
        await riders.session.offerUnfinishedRide()
        #expect(riders.session.unfinishedRide == nil, "Alex isn't offered Sam's ride")
        await riders.switchTo(try #require(riders.riders.first))
        await riders.session.offerUnfinishedRide()
        #expect(riders.session.unfinishedRide != nil)
    }

    @Test func theCompanionNamesTheRiderAndOnlyTheirPhoneDrivesTheRide() throws {
        let riders = riders()
        let app = riders.session
        app.startZephyrRide(route: try #require(RouteLibrary.route(id: "polder-loop")))
        guard case .status(let status) = app.rideRemoteMessage else { Issue.record("no status"); return }
        #expect(status.riderID == "mock-sam" && status.riderName == "Sam Rider")
        #expect(RideRemoteAccess.allowsControl(phone: "mock-sam", rider: status.riderID))
        #expect(!RideRemoteAccess.allowsControl(phone: "mock-alex", rider: status.riderID))
    }

    @Test func eachRidersOwnSensorsComeAndGoWithThemAndTheTrainerStays() async throws {
        let riders = riders()
        let trainer = try #require(riders.device.trainer as? MockTrainer)
        trainer.connect(MockTrainer.kickr)
        trainer.connect(MockTrainer.powerMeter)
        trainer.connect(MockTrainer.cadence)
        let sam = try #require(riders.riders.first), alex = try #require(riders.riders.last)

        await riders.switchTo(alex)
        #expect(trainer.connectedPowerMeter == nil && trainer.connectedCadence == nil, "Sam's sensors let go")
        #expect(trainer.state == .connected(MockTrainer.kickr.name), "the Mac's trainer stays")

        await riders.switchTo(sam)
        #expect(trainer.connectedPowerMeter == MockTrainer.powerMeter.name && trainer.connectedCadence == MockTrainer.cadence.name)

        await riders.switchTo(alex)
        riders.session.setSharesSensors(true)
        trainer.connect(MockTrainer.powerMeter)
        await riders.switchTo(sam)
        await riders.switchTo(alex)
        #expect(trainer.connectedPowerMeter != nil, "Alex rides with any sensors connected")
    }
}
