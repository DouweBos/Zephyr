import Foundation
import Testing
import ZephyrKit
@testable import Zephyr

@MainActor
struct ZephyrRideTests {
    struct Setup {
        let app: AppSession, ride: ZephyrRideSession, trainer: MockTrainer
    }

    private func ride(on id: String = "polder-loop", workout: Bool = false) throws -> Setup {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        let route = try #require(EngineRoutes.route(id: id))
        if workout {
            let template = try #require(WorkoutLibrary.templates(in: .threshold).first)
            app.openZephyrRide(template: template)
            let matched = RouteWorkout(steps: template.steps(for: .indoor), ftp: app.training.ftp, physics: app.ridePhysics,
                                       route: route, startM: 0)
            app.startZephyrRide(route: route, workout: matched)
            app.zephyrRide?.worldLoading(.ready)
        } else {
            app.startZephyrRide(route: route)
            app.zephyrRide?.worldLoading(.ready)
        }
        return Setup(app: app, ride: try #require(app.zephyrRide), trainer: trainer)
    }

    /// In Marit Dahl's group on the flat Windmill Run, where she is right now: nobody rides round you otherwise, so
    /// this is where the draft is. The world riders' routes are built first, as the launch's warm-up does.
    private func rideInAGroup(workout: Bool = false) async throws -> (setup: Setup, watts: Double) {
        await RouteWarmUp.shared.worldRidersReady()
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        let pacer = try #require(app.pacers().first { $0.matches("Marit") })
        let route = try #require(EngineRoutes.route(id: pacer.routeID))
        let template = workout ? try #require(WorkoutLibrary.templates(in: .threshold).first) : nil
        let matched = template.map {
            RouteWorkout(steps: $0.steps(for: .indoor), ftp: app.training.ftp, physics: app.ridePhysics, route: route, startM: 0)
        }
        app.startZephyrRide(route: route, workout: matched, template: template, pacer: pacer)
        app.zephyrRide?.worldLoading(.ready)
        let setup = Setup(app: app, ride: try #require(app.zephyrRide), trainer: trainer)
        return (setup, pacer.wattsPerKg * app.training.profile.weightKg)
    }

    /// The route list is the engine's library: every route of the level's routes.json, in its order, as the engine built it.
    @Test func theRouteListIsTheEnginesLibrary() throws {
        let file = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../world/level/aeolia/routes.json").standardizedFileURL
        let json = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
        let ids = try #require(json["routes"] as? [[String: Any]]).compactMap { $0["id"] as? String }
        #expect(EngineRoutes.all.map(\.id) == ids)
        #expect(EngineRoutes.classics.map(\.id) == ["ventoux-bedoin", "alpe-dhuez", "stelvio-prato", "koppenberg"])
        let walls = try #require(EngineRoutes.route(id: "three-walls"))
        #expect(walls.style == .hills && walls.isLoop && walls.lengthM > 30_000)
        #expect(!walls.segments.isEmpty && !walls.surfaces.isEmpty && !walls.climbs.isEmpty && walls.track.count > walls.points.count)
        #expect(RouteBook.route(id: "three-walls") == walls, "ZephyrKit's events and badges read the same library")
        let text = try #require(EngineRoutes.rideJSON(for: walls) as? EngineRoutes.RawJSON).text
        let ride = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])
        #expect((ride["roomRight"] as? [Double])?.isEmpty == false && ride["id"] as? String == "three-walls")
    }

    /// A library route's room is measured off the main thread before the ride opens, then handed over as the engine wrote it.
    @Test func aRouteIsMeasuredForRidingBeforeTheRideOpens() async throws {
        let app = AppSession.mock()
        let route = try #require(EngineRoutes.route(id: "koppenberg"))
        #expect(await app.readyToRide(route))
        #expect(EngineRoutes.isRideReady(route) && app.zephyrRideStarting == nil)
        #expect(EngineRoutes.rideJSON(for: route) is EngineRoutes.RawJSON)
        #expect(EngineRoutes.isRideReady(AppSession.freeRideStart.route), "a free ride needs no measuring")
        await app.startZephyrRideWhenReady(route: route)
        #expect(app.zephyrRide?.route.id == "koppenberg")
    }

    @Test func powerMovesTheRiderAlongTheRoad() throws {
        let setupRide = try ride()
        let ride = setupRide.ride, trainer = setupRide.trainer
        trainer.simulate(power: 250)
        ride.start()
        for _ in 1...600 { ride.tick(dt: 0.1) }
        #expect(ride.ridden > 400)
        #expect(ride.speed * 3.6 > 25)
        #expect(ride.seconds >= 59)
    }

    @Test func startWaitsForTheWorldAndGoesAsSoonAsItsIn() throws {
        let app = AppSession.mock()
        app.startZephyrRide(route: try #require(EngineRoutes.route(id: "polder-loop")))
        let ride = try #require(app.zephyrRide)
        #expect(!ride.isWorldReady)
        ride.start()
        #expect(ride.phase == .ready)
        #expect(ride.startsWhenReady)
        ride.worldLoading(.building(0.5))
        #expect(ride.phase == .ready)
        ride.worldLoading(.ready)
        #expect(ride.phase == .riding)
        #expect(!ride.startsWhenReady)
    }

    @Test func pedallingStartsTheRideOnlyOnceTheWorldIsIn() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        app.startZephyrRide(route: try #require(EngineRoutes.route(id: "polder-loop")))
        let ride = try #require(app.zephyrRide)
        trainer.simulate(power: 180)
        ride.second()
        #expect(ride.phase == .ready)
        ride.worldLoading(.ready)
        #expect(ride.phase == .ready)
        ride.second()
        #expect(ride.phase == .riding)
    }

    @Test func theRiderRidesInTheGroupsDraftAndTheTrainerFeelsIt() async throws {
        let (setup, watts) = try await rideInAGroup()
        let ride = setup.ride, trainer = setup.trainer
        trainer.simulate(power: watts)
        ride.start()
        var drafted = 0.0
        for _ in 1...3000 {
            ride.tick(dt: 0.05)
            drafted = max(drafted, ride.draft)
        }
        #expect(ride.packDistances.filter { abs($0 - ride.distance) < 40 }.count >= 4)
        #expect(drafted > 0.2)
        #expect(ride.standings.count == 8)
        #expect(ride.standings.contains { $0.isYou })
        #expect(trainer.draft == (ride.draft * 20).rounded() / 20)
    }

    @Test func theDraftBadgeSaysTheWattsTheDraftSavesAtYourSpeed() async throws {
        let (setup, watts) = try await rideInAGroup()
        let ride = setup.ride
        setup.trainer.simulate(power: watts)
        ride.start()
        // Read the badge while you sit in: at a steady W/kg you can roll off the front where the pacer eases down a
        // descent, and where that is depends on the hour the pacer's group is placed at.
        var best = (draft: 0.0, watts: 0.0)
        for _ in 1...400 {
            ride.tick(dt: 0.05)
            if ride.draft > best.draft { best = (ride.draft, ride.draftWatts) }
        }
        #expect(best.draft > 0.05)
        #expect(best.watts > 5)
        let remote = RideRemoteStatus(title: "", phase: .riding, speed: 36, distance: 0, elapsedSec: 0, grade: 0, draft: 0.3)
        #expect(abs((remote.draftWatts ?? 0) - RidePhysics(riderKg: 60).draftSaving(speed: 10, draft: 0.3)) < 0.001)
    }

    @Test func freeRideSimulatesTheGradeAndAWorkoutHoldsItsTarget() throws {
        let setupFree = try ride(on: "col-du-vent")
        let free = setupFree.ride, freeTrainer = setupFree.trainer
        free.start()
        #expect(freeTrainer.grade != nil)
        #expect(freeTrainer.target == nil)

        let setupWorkout = try ride(workout: true)
        let workout = setupWorkout.ride, trainer = setupWorkout.trainer
        workout.start()
        #expect(trainer.target != nil)
        workout.toggleErg()
        #expect(trainer.target == nil)
        #expect(trainer.grade != nil)
    }

    @Test func aWorkoutInErgNeverTellsTheTrainerTheRoad() async throws {
        // In a pacer's group, ERG switched on: the Windmill Run's bricks and the group's draft may never reach a held
        // ERG target. A pacer start rides the workout on the road, so ERG is the rider's choice here.
        let (setup, watts) = try await rideInAGroup(workout: true)
        let ride = setup.ride, trainer = setup.trainer
        trainer.simulate(power: watts)
        ride.toggleErg()
        let (simulations, drafts) = (trainer.simulationWrites, trainer.draftWrites)
        ride.start()
        var drafted = 0.0
        for _ in 1...2400 {
            ride.tick(dt: 0.05)
            drafted = max(drafted, ride.draft)
        }
        #expect(ride.player?.ergStatus == .holding)
        #expect(trainer.target == ride.player?.targetWatts)
        #expect(trainer.simulationWrites == simulations && trainer.draftWrites == drafts)
        // The world stays honest: the draft and the surface still move the rider at that power.
        #expect(drafted > 0.1)
        #expect(ride.ridden > 500)
        // Off ERG the road takes over.
        ride.toggleErg()
        #expect(trainer.target == nil && trainer.simulationWrites == simulations + 1)
    }

    @Test func aHeavierRiderClimbsSlowerByTheirProfileWeight() async throws {
        // Up the Alpe's hairpins at 250 W for a minute: 60 kg against 90 kg on the rider's profile.
        var climbed: [Double] = []
        for kg in [60.0, 90.0] {
            let app = AppSession.mock()
            await app.training.updateProfile { $0.weightKg = kg }
            let trainer = try #require(app.trainer as? MockTrainer)
            app.startZephyrRide(route: try #require(EngineRoutes.route(id: "alpe-dhuez")), startM: 12_000)
            let ride = try #require(app.zephyrRide)
            ride.worldLoading(.ready)
            trainer.simulate(power: 250)
            ride.start()
            for _ in 1...600 { ride.tick(dt: 0.1) }
            climbed.append(ride.ridden)
        }
        #expect(climbed[1] < climbed[0] * 0.85)
    }

    @Test func theSurfaceSetsRollingResistanceAndRoadFeel() throws {
        // Polder Classic starts in Polder Cross's brick village centre.
        let setup = try ride(on: "polder-classic")
        let ride = setup.ride, trainer = setup.trainer
        trainer.simulate(power: 250)
        ride.start()
        for _ in 1...60 { ride.tick(dt: 0.1) }
        #expect(ride.surface == .bricks)
        #expect(trainer.crr == RoadSurface.bricks.crr)
        #expect(trainer.roadFeel.surface == "bricks")
        #expect(trainer.roadFeel.intensity > 0)
        ride.togglePause()
        #expect(trainer.roadFeel.intensity == 0)
    }

    @Test func aSavedRideKeepsItsDistanceAndClimbing() throws {
        let setupRide = try ride(on: "beech-hills")
        let ride = setupRide.ride, trainer = setupRide.trainer, app = setupRide.app
        let before = app.training.activities.count
        trainer.simulate(power: 220)
        ride.start()
        for _ in 1...1500 { ride.tick(dt: 0.1) }
        ride.finish()
        app.saveRide()
        let activity = try #require(ride.savedActivity)
        #expect(activity.distanceM ?? 0 > 500)
        #expect(app.training.activities.count == before + 1)
        app.closeZephyrRide()
        #expect(app.zephyrRide == nil)
    }

    @Test func aWorkoutOnAClassicClimbHoldsItsTargetAndCountsLikeAnyRide() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        let template = try #require(WorkoutLibrary.templates(in: .threshold).first)
        let alpe = try #require(EngineRoutes.route(id: "alpe-dhuez"))
        let matched = try #require(RouteWorkout.best(for: template, ftp: app.training.ftp, physics: app.ridePhysics,
                                                     routes: [alpe]))
        let before = app.training.activities.count
        app.openZephyrRide(template: template)
        app.startZephyrRide(route: alpe, workout: matched)
        app.zephyrRide?.worldLoading(.ready)
        let ride = try #require(app.zephyrRide)
        trainer.simulate(power: 230)
        ride.start()
        for _ in 1...1800 { ride.tick(dt: 0.1) }
        // On the Alpe's ramps the trainer still hears only the workout's target.
        #expect(alpe.climb(near: ride.distance, within: 0) != nil)
        #expect(trainer.target == ride.player?.targetWatts && trainer.simulationWrites == 0)
        ride.finish()
        app.saveRide()
        let activity = try #require(ride.savedActivity)
        #expect((activity.tss ?? 0) > 0 && (activity.elevationM ?? 0) > 10)
        #expect(app.training.activities.count == before + 1)
    }

    @Test func aFreeRideGrowsTheRoadTheWayTheRiderTurns() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        app.startZephyrRide(route: AppSession.freeRideStart.route)
        app.zephyrRide?.worldLoading(.ready)
        let ride = try #require(app.zephyrRide)
        let first = try #require(ride.freeRide?.traversals.first)
        #expect(!ride.route.isLoop)
        #expect(ride.junctionAhead?.name == "Bergrade")
        ride.setTurn(.right)
        #expect(ride.nextTurn == .right)
        trainer.simulate(power: 400)
        ride.start()
        var k = 0
        while ride.freeRide?.traversals.count == 1, k < 20_000 {
            k += 1
            ride.tick(dt: 0.1)
        }
        let next = try #require(ride.freeRide?.traversals.last)
        #expect(next != first)
        #expect(next == WorldMap.aeolia.next(after: first, turn: .right))
        #expect(ride.route.lengthM > WorldMap.aeolia.roads[first.road].lengthM)
    }

    @Test func turnCardsShowNearAForkPickAWayAndGoOnceItsPassed() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        app.startZephyrRide(route: AppSession.freeRideStart.route)
        app.zephyrRide?.worldLoading(.ready)
        let ride = try #require(app.zephyrRide)
        trainer.simulate(power: 400)
        ride.start()
        func pedal(until done: () -> Bool) {
            var k = 0
            while !done(), k < 40_000 {
                k += 1
                ride.tick(dt: 0.1)
            }
        }
        // Cards appear within the lead of a fork, the straightest way chosen.
        pedal(until: { ride.shownTurnCards.map { !$0.locked } ?? false })
        let cards = try #require(ride.shownTurnCards)
        #expect(cards.toJunctionM <= TurnChoice.leadM && cards.branches.count > 1)
        // An arrow picks the card beside the chosen one; clicking one picks it.
        let left = cards.step(left: true) != nil
        ride.stepTurn(left: left)
        let stepped = try #require(ride.shownTurnCards)
        #expect(stepped.chosen == cards.chosen + (left ? -1 : 1) && ride.nextTurn == stepped.chosenBranch?.turn)
        ride.setTurn(cards.branches[0].turn)
        #expect(ride.shownTurnCards?.chosen == 0)
        // Within sight the way is laid as chosen and the arrows can't change it.
        pedal(until: { ride.shownTurnCards?.locked == true })
        let laid = try #require(ride.shownTurnCards)
        #expect(laid.junction == cards.junction && laid.chosenBranch?.road == cards.branches[0].road)
        ride.stepTurn(left: false)
        #expect(ride.shownTurnCards?.chosen == laid.chosen)
        // Past the junction they go.
        pedal(until: { ride.shownTurnCards?.junction != cards.junction })
        #expect(ride.shownTurnCards?.locked != true || ride.shownTurnCards?.junction != cards.junction)
        let road = try #require(ride.freeRide?.traversals[1])
        #expect(WorldMap.aeolia.roads[road.road].name == cards.branches[0].road)
    }

    @Test func todaysRideOpensInTheWorldOnItsRoute() async throws {
        let app = AppSession.mock()
        let session = try #require(app.plannedRideThisWeek)
        app.rideSession(session)
        #expect(app.selectedTab == .zephyrRide)
        #expect(app.zephyrRideWorkout?.session?.id == session.id)
        #expect(app.takeZephyrRideWorkoutToOpen())
        #expect(!app.takeZephyrRideWorkoutToOpen())
        #expect(app.ride == nil)
        // The menu and -ZephyrAction startRide go the same way (on a day with a ride).
        if app.training.todaysSessions.contains(where: { $0.id == session.id }) {
            app.clearZephyrRideWorkout()
            await app.handle(.startRide)
            #expect(app.zephyrRideWorkout?.session?.id == session.id)
        }
        // Straight onto the best route, carrying the planned session to the saved ride.
        await app.rideWorkoutNow(template: try #require(session.rideTemplate), session: session)
        app.zephyrRide?.worldLoading(.ready)
        #expect(app.zephyrRide?.plannedSession?.id == session.id)
        #expect(app.zephyrRide?.workout != nil)
    }

    @Test func aFinishedWorkoutCompletesTheSessionAndFeedsTheLoad() async throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        let session = try #require(app.plannedRideThisWeek)
        let fatigue = app.training.today?.fatigue ?? 0
        await app.rideWorkoutNow(template: try #require(session.rideTemplate), session: session)
        app.zephyrRide?.worldLoading(.ready)
        let ride = try #require(app.zephyrRide)
        trainer.simulate(power: 240)
        ride.start()
        for _ in 1...9000 { ride.tick(dt: 0.1) }
        ride.finish()
        app.saveRide()
        // The backend completes the session from the uploaded ride.
        await app.rideUpload?.value
        let activity = try #require(ride.savedActivity)
        #expect(activity.plannedSessionID == session.id)
        #expect(ride.compliance != nil)
        let done = try #require(app.training.session(id: session.id))
        #expect(done.status == .completed && done.activityID == activity.id)
        #expect((app.training.today?.fatigue ?? 0) > fatigue)
    }

    @Test func whenTheWorkoutEndsTheRideRidesOnTheRoad() throws {
        let setup = try ride(on: "beech-hills", workout: true)
        let ride = setup.ride, trainer = setup.trainer
        trainer.simulate(power: 220)
        ride.start()
        while ride.player?.isFinished == false { ride.skipInterval() }
        ride.second()
        #expect(ride.phase == .riding)
        #expect(trainer.target == nil && trainer.simulationWrites > 0)
        for _ in 1...700 { ride.tick(dt: 0.1) }
        ride.finish()
        #expect(ride.savedActivity != nil)
    }

    @Test func intervalChangesAndSegmentsChime() throws {
        let setup = try ride(on: "beech-hills", workout: true)
        let ride = setup.ride
        setup.trainer.simulate(power: 220)
        ride.start()
        var chimed = false
        for _ in 0..<3_600 where !chimed {
            ride.second()
            chimed = ride.takeCues().contains(.intervalChange)
        }
        #expect(chimed, "the first interval change rings")
        #expect(ride.takeCues().isEmpty, "taken once")

        let crit = try self.ride(on: "harbour-crit")
        crit.trainer.simulate(power: 260)
        crit.ride.start()
        var cues: [SoundCue] = []
        for k in 1...1200 {
            crit.ride.tick(dt: 0.1)
            cues += crit.ride.takeCues()
        }
        #expect(cues.contains(.segmentStart) && cues.contains(.segmentFinish))
        #expect(!cues.contains(.intervalChange), "a free ride has no intervals")
    }

    @Test func theRouteSaysWhyItFitsTheWorkout() {
        #expect(RouteDetailView.headline(.climbs(share: 0.82)) == "Climbs for the efforts")
        #expect(RouteDetailView.reason(.climbs(share: 0.82)).hasPrefix("82% of the hard work lands on climbs"))
        #expect(RouteDetailView.headline(.flat(gainPerKm: 3.4)) == "Flat and steady")
        #expect(RouteDetailView.reason(.flat(gainPerKm: 3.4)).contains("3 m of climbing per km"))
    }

    @Test func aWorkoutOpensZephyrRideWithoutAnAccount() throws {
        let app = AppSession.mock(signedIn: false)
        #expect(AppTab.tabs(signedIn: false).contains(.zephyrRide))
        #expect(AppTab.tabs(signedIn: true).contains(.zephyrRide))
        let template = try #require(WorkoutLibrary.templates(in: .vo2max).first)
        app.openZephyrRide(template: template)
        #expect(app.selectedTab == .zephyrRide)
        #expect(app.zephyrRideWorkout?.template == template)
        #expect(!app.showsSignIn)
    }
}

@MainActor
struct RiderListTests {
    @Test func gapsReadAheadPlusBehindMinus() {
        #expect(RiderListCard.gap(3.6) == "+4s")
        #expect(RiderListCard.gap(-12.2) == "−12s")
        #expect(RiderListCard.gap(0.3) == "0s")
        #expect(RiderListCard.gap(-73) == "−1:13")
    }
}
