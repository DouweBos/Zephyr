import AppKit
import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// The iPhone as the Mac ride's companion: what the Mac sends and when, the phone coming up for a ride, and its
/// commands leaving the trainer to the workout or the road. Renders to `build/snapshots/world/companion-*.png`.
@MainActor
@Suite(.serialized)
struct RideCompanionTests {
    private func tick(_ ride: ZephyrRideSession, seconds: Int, from start: inout Date) {
        for _ in 0..<(seconds * 10) {
            start = start.addingTimeInterval(0.1)
            ride.tick(dt: 0.1)
        }
    }

    private func riding(_ app: AppSession, route id: String = "polder-loop") throws -> ZephyrRideSession {
        app.startZephyrRide(route: try #require(EngineRoutes.route(id: id)))
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        try #require(app.trainer as? MockTrainer).simulate(power: 210)
        ride.start()
        return ride
    }

    @Test func theMacSendsTheSetupOnceAndAgainWhenItChanges() throws {
        let app = AppSession.mock()
        let ride = try riding(app)
        var key: String?
        let setup = { app.zephyrRide?.remoteSetup }
        let first = RideRemoteHost.outgoing(app.rideRemoteMessage, phoneHas: &key, setup: setup)
        guard case .setup(let sent) = first.first else { Issue.record("no setup first"); return }
        #expect(first.count == 2 && sent.routeID == "polder-loop" && sent.steps == nil)
        #expect(RideRemoteHost.outgoing(app.rideRemoteMessage, phoneHas: &key, setup: setup).count == 1)
        // A workout started from here is a new setup: its steps and where its intervals fall.
        app.startWorkoutInRide(try #require(WorkoutLibrary.templates(in: .threshold).first))
        let workout = RideRemoteHost.outgoing(app.rideRemoteMessage, phoneHas: &key, setup: setup)
        guard case .setup(let withWorkout) = workout.first else { Issue.record("no new setup"); return }
        #expect(withWorkout.steps?.isEmpty == false && withWorkout.intervals?.isEmpty == false)
        #expect(RideRemoteHost.outgoing(app.rideRemoteMessage, phoneHas: &key, setup: setup).count == 1)
        // The ride closed, the phone starts over with the next.
        ride.finish()
        app.closeZephyrRide()
        #expect(RideRemoteHost.outgoing(app.rideRemoteMessage, phoneHas: &key, setup: setup) == [.idle])
        #expect(key == nil)
    }

    @Test func thePhoneRebuildsTheRoadAndComesUpOncePerRide() throws {
        let mac = AppSession.mock(), phone = AppSession.mock()
        phone.device = .phone
        let ride = try riding(mac)
        var clock = Date.now
        tick(ride, seconds: 20, from: &clock)
        let client = phone.rideRemoteClient
        client.receive(.hello(RideRemoteHello()))
        client.receive(.setup(ride.remoteSetup))
        client.receive(mac.rideRemoteMessage)
        #expect(phone.showsRideRemote)
        #expect(!client.isIncompatible)
        let course = try #require(client.course)
        let status = try #require(client.status)
        #expect(course.route.lengthM == ride.route.lengthM)
        let here = course.route.position(at: course.local(status.position ?? 0)), there = ride.route.position(at: ride.distance)
        #expect(hypot(here.x - there.x, here.y - there.y) < 1)
        #expect(status.pack?.count == ride.packDistances.count)
        // Closed, it stays closed for this ride; it goes when the Mac's ride does.
        phone.closeRideRemote()
        client.receive(mac.rideRemoteMessage)
        #expect(!phone.showsRideRemote)
        ride.finish()
        mac.closeZephyrRide()
        client.receive(mac.rideRemoteMessage)
        #expect(client.status == nil && client.course == nil)
        // The Mac's next ride brings it up again.
        _ = try riding(mac, route: "beech-hills")
        client.receive(mac.rideRemoteMessage)
        #expect(phone.showsRideRemote)
        phone.companionRideChanged(to: nil)
        #expect(!phone.showsRideRemote)
        // A Mac on another protocol: the companion says so instead of offering controls.
        client.receive(.hello(RideRemoteHello(version: RideRemoteCodec.version - 1)))
        #expect(client.isIncompatible)
    }

    @Test func anIPadRidingHostsAnIPhoneAsItsCompanion() throws {
        let pad = AppSession.mock(), phone = AppSession.mock()
        (pad.device, phone.device) = (.pad, .phone)
        // Not riding, the iPad is a companion like the phone; riding, it hosts and is never one.
        #expect(pad.rideRemoteRole == .companion && phone.rideRemoteRole == .companion)
        let ride = try riding(pad)
        #expect(pad.rideRemoteRole == .host && pad.hostsRideRemote)
        pad.companionRideChanged(to: "a-mac-ride")
        #expect(!pad.showsRideRemote && !pad.offersRideRemote)
        var clock = Date.now
        tick(ride, seconds: 20, from: &clock)
        let client = phone.rideRemoteClient
        client.receive(.hello(RideRemoteHello()))
        client.receive(.setup(ride.remoteSetup))
        client.receive(pad.rideRemoteMessage)
        let status = try #require(client.status)
        #expect(phone.showsRideRemote && status.host == .iPad && status.hostName == "iPad")
        #expect(try #require(client.course).route.lengthM == ride.route.lengthM)
        // The phone's taps drive the iPad's ride.
        pad.performRideRemote(.togglePause)
        #expect(ride.isPaused)
        // The ride closed, the iPad stops hosting, says so, and goes back to being a companion.
        ride.finish()
        pad.closeZephyrRide()
        #expect(pad.rideRemoteRole == .companion && !pad.hostsRideRemote)
        client.receive(pad.rideRemoteMessage)
        #expect(client.status == nil && !phone.showsRideRemote)
    }

    @Test func theMacHostsWhetherOrNotItRides() throws {
        let mac = AppSession.mock()
        #expect(mac.device == .mac && mac.rideRemoteRole == .host)
        _ = try riding(mac)
        #expect(mac.rideRemoteRole == .host && mac.rideRemoteMessage != .idle)
        #expect(RideRemoteRole(isMac: true, signedIn: true, awake: false, riding: true) == .none)
        #expect(RideRemoteRole(isMac: false, signedIn: false, awake: true, riding: true) == .none)
        #expect(RideRemoteRole(isMac: false, signedIn: true, awake: true, riding: false) == .companion)
    }

    @Test func aDroppedLinkHoldsTheRideWhileItReconnectsThenLetsItGo() async throws {
        let mac = AppSession.mock(), phone = AppSession.mock()
        phone.device = .phone
        _ = try riding(mac)
        let client = phone.rideRemoteClient
        // The grace runs out when the test says, so a busy machine can't stretch or race it.
        client.wait = { _ in }
        client.receive(.hello(RideRemoteHello()))
        client.receive(mac.rideRemoteMessage)
        #expect(phone.showsRideRemote && !client.isReconnecting)
        // The phone went to the background: the companion stays up, waiting to catch up.
        client.suspend()
        #expect(phone.showsRideRemote && client.status != nil && client.isReconnecting)
        client.receive(mac.rideRemoteMessage)
        #expect(phone.showsRideRemote && !client.isReconnecting)
        // A dropped link the Mac doesn't come back on lets the ride go after the grace.
        client.linkLost()
        #expect(phone.showsRideRemote && client.isReconnecting)
        await client.holding?.value
        #expect(!phone.showsRideRemote && client.status == nil)
        // The Mac saying its ride closed closes the companion at once.
        client.receive(mac.rideRemoteMessage)
        #expect(client.status != nil)
        client.receive(.idle)
        #expect(!phone.showsRideRemote && client.status == nil)
    }

    @Test func theFinishedRideGoesToThePhoneAsTheMacsSummary() throws {
        let app = AppSession.mock()
        let short = try riding(app)
        var clock = Date.now
        tick(short, seconds: 20, from: &clock)
        short.finish()
        guard case .status(let tooShort) = app.rideRemoteMessage else { Issue.record("no status"); return }
        #expect(tooShort.summary == .init(isSaved: false))
        app.closeZephyrRide()
        let ride = try riding(app)
        tick(ride, seconds: 200, from: &clock)
        ride.finish()
        guard case .status(let saved) = app.rideRemoteMessage, let summary = saved.summary else { Issue.record("no summary"); return }
        let activity = try #require(ride.savedActivity)
        #expect(summary.isSaved && summary.durationSec == activity.durationSec && summary.distanceM == activity.distanceM)
        #expect(summary.tss == activity.tss && summary.normalizedPower == activity.normalizedPower)
        // Riding, there's no summary.
        app.closeZephyrRide()
        _ = try riding(app)
        guard case .status(let riding) = app.rideRemoteMessage else { Issue.record("no status"); return }
        #expect(riding.summary == nil)
    }

    @Test func workoutsFromThePhoneLeaveTheResistanceToTheWorkoutOrTheRoad() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        let ride = try riding(app)
        var clock = Date.now
        tick(ride, seconds: 20, from: &clock)
        // Riding free, the road sets the resistance.
        #expect(trainer.grade != nil && trainer.target == nil)
        // A library workout from the phone starts from here in ERG, and doesn't count as today's session.
        let template = try #require(WorkoutLibrary.templates(in: .threshold).first { $0.id != app.todaysRideToStart?.template.id })
        app.performRideRemote(.startWorkout(template.id))
        tick(ride, seconds: 30, from: &clock)
        #expect(ride.template?.id == template.id && ride.plannedSession == nil)
        #expect(ride.isErg && trainer.target != nil && trainer.grade == nil)
        // SIM from the phone: the road takes over and the workout still counts.
        app.performRideRemote(.toggleErg)
        tick(ride, seconds: 10, from: &clock)
        #expect(trainer.grade != nil && trainer.target == nil && ride.isRidingWorkout)
        #expect(ride.remoteStatus.workoutSec == ride.player?.position)
        // An unknown workout id does nothing.
        app.performRideRemote(.startWorkout("no-such-workout"))
        #expect(ride.template?.id == template.id)
    }

    @Test func theCompanionRenders() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        var clock = Date.now
        // Riding a workout round Beech Hills with the group.
        MinimapBackdrop.prepare()
        let workout = try riding(app, route: "beech-hills")
        tick(workout, seconds: 120, from: &clock)
        app.startWorkoutInRide(try #require(WorkoutLibrary.template(id: "vo2-5x4")))
        // Into the first hard interval, on target.
        workout.skipInterval()
        trainer.simulate(power: try #require(workout.player?.askedWatts) * 1.02)
        tick(workout, seconds: 100, from: &clock)
        try render(app, workout, name: "companion-workout")
        try render(app, workout, name: "companion-large-text", typeSize: .accessibility3, height: 2600)
        // Riding free.
        workout.finish()
        app.closeZephyrRide()
        let free = try riding(app)
        trainer.simulate(power: 180)
        tick(free, seconds: 240, from: &clock)
        try render(app, free, name: "companion-free")
        free.gallery.store = RideGalleryStore(root: FileManager.default.temporaryDirectory.appendingPathComponent("companion-gallery"))
        defer { try? FileManager.default.removeItem(at: free.gallery.store.root) }
        try still(free, .scenic, "Harbour light")
        try still(free, .manual, "Your shot at 0:04:00")
        free.finish()
        try render(app, free, name: "companion-finished")
    }

    @Test func aMaxSustainableRepReadsByFeelOnThePhoneAsOnTheMac() async throws {
        let app = AppSession.mock()
        let template = try #require(WorkoutLibrary.template(id: "vo2-5x4"))
        await app.training.setMaxSustainableEffort(true, for: template)
        let ride = try riding(app, route: "beech-hills")
        var clock = Date.now
        tick(ride, seconds: 30, from: &clock)
        app.startWorkoutInRide(template)
        while ride.player?.current?.maxSustainable != true, ride.player?.isFinished == false { ride.skipInterval() }
        tick(ride, seconds: 20, from: &clock)
        let guide = try #require(ride.player?.guideWatts)
        let interval = try #require(ride.remoteStatus.interval)
        #expect(interval.guideWatts == guide && interval.targetText == "By feel")
        #expect(RideRemoteStatus.guideText(interval.guideWatts) == "About \(guide) W as a guide")
        let live = CompanionLiveState(status: ride.remoteStatus, now: clock)
        #expect(live.interval?.targetText == "By feel" && live.interval?.isErg == false, "the trainer rides the road")
        try render(app, ride, name: "companion-by-feel")
    }

    @Test func aRaceGoesToThePhoneFromThePenToTheResult() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        let event = RideEvent(id: "companion-race", kind: .race, name: "Harbour Crit City", start: .now.addingTimeInterval(300),
                              routeID: "harbour-crit", laps: 1, fieldSize: 12)
        app.joinEvent(event, penSeconds: 20)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        guard case .status(let pen) = app.rideRemoteMessage else { Issue.record("no status"); return }
        #expect(pen.event?.penSeconds == 20 && pen.event?.name == event.name && pen.event?.distanceM == event.distanceM)
        // Rivals picked from the phone in the pen.
        let pick = try #require(pen.event?.rivalPicks?.around.first ?? pen.event?.rivalPicks?.faster.first)
        ride.perform(.rival(pick.id))
        #expect(ride.rivalIDs == [pick.id] && ride.remoteStatus.event?.rivalPicks?.rivals.map(\.id) == [pick.id])
        try render(app, ride, name: "companion-race-pen", height: 900)
        ride.penSeconds = 0
        ride.start()
        trainer.simulate(power: app.training.ftp * 1.1)
        var clock = Date.now
        tick(ride, seconds: 240, from: &clock)
        let racing = ride.remoteStatus.event
        #expect((racing?.penSeconds ?? 0) == 0 && racing?.position != nil && racing?.position == ride.racePosition && racing?.finish == nil)
        #expect(racing?.position?.ahead != nil && racing?.position?.rivals?.map(\.id) == [pick.id])
        #expect(ride.remoteStatus.rivals?.count == 1)
        try render(app, ride, name: "companion-race")
        while ride.eventFinishedSec == nil, ride.seconds < 1_200 { tick(ride, seconds: 1, from: &clock) }
        tick(ride, seconds: 3, from: &clock)
        // Over the line the phone shows your finish, as the Mac's HUD does, then the result in the summary.
        #expect(ride.remoteStatus.event?.finish == ride.eventResult && ride.remoteStatus.event?.finish != nil)
        ride.finish()
        guard case .status(let done) = app.rideRemoteMessage else { Issue.record("no status"); return }
        #expect(done.summary?.eventResult != nil && done.summary?.eventResult == ride.savedActivity?.eventResult)
        try render(app, ride, name: "companion-race-finished")
        app.closeZephyrRide()
    }

    @Test func aGroupRidesBottleAndFenceGoToThePhone() throws {
        let app = AppSession.mock()
        let trainer = try #require(app.trainer as? MockTrainer)
        let event = RideEvent(id: "companion-group", kind: .groupRide, name: "Coastal Coffee Ride", start: .now, routeID: "harbour-crit",
                              laps: 8, band: 1.8...2.3, fieldSize: 14)
        app.joinEvent(event, penSeconds: 0)
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        ride.start()
        var clock = Date.now
        trainer.simulate(power: 2.05 * app.training.profile.weightKg)
        tick(ride, seconds: 120, from: &clock)
        // Sat up off the back: the bottle on the phone, taken from it.
        trainer.simulate(power: 70)
        while ride.remoteStatus.event?.catchUp == nil, ride.seconds < 400 { tick(ride, seconds: 1, from: &clock) }
        #expect(ride.remoteStatus.event?.catchUp?.isReady == true)
        try render(app, ride, name: "companion-group-ride-dropped")
        ride.perform(.stickyBottle)
        #expect(ride.remoteStatus.event?.catchUp?.isTowing == true)
        // Off the front: the fence's countdown on the phone.
        trainer.simulate(power: 520)
        while ride.remoteStatus.event?.fence == nil, ride.seconds < 900 { tick(ride, seconds: 1, from: &clock) }
        #expect(ride.remoteStatus.event?.fence != nil)
        try render(app, ride, name: "companion-group-ride-fence")
        app.closeZephyrRide()
    }

    /// A gallery still as Zephyr World would write it: sky over sea over land.
    private func still(_ ride: ZephyrRideSession, _ kind: RideMoment.Kind, _ caption: String) throws {
        let moment = RideMoment(kind: kind, caption: caption, second: ride.seconds, distance: ride.distance)
        ride.gallery.take(moment, keeping: ride.gallery.stills.map(\.moment) + [moment])
        let context = try #require(CGContext(data: nil, width: 320, height: 180, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        for (k, color) in [(0, CGColor(red: 0.45, green: 0.7, blue: 0.35, alpha: 1)), (60, CGColor(red: 0.2, green: 0.45, blue: 0.7, alpha: 1)),
                           (100, CGColor(red: 0.6, green: 0.8, blue: 0.95, alpha: 1))] {
            context.setFillColor(color)
            context.fill(CGRect(x: 0, y: k, width: 320, height: 180 - k))
        }
        for request in ride.gallery.takeRequests() {
            try FileManager.default.createDirectory(at: request.file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let image = try #require(context.makeImage())
            try #require(RideGallery.jpeg(image, quality: 0.8)).write(to: request.file)
            ride.gallery.written(request.id, ok: true)
        }
    }

    /// The phone's screen for the Mac's ride as the Mac would send it, at an iPhone's width.
    private func render(_ app: AppSession, _ ride: ZephyrRideSession, name: String, typeSize: DynamicTypeSize = .large,
                        height: CGFloat = 1500) throws {
        let client = RideRemoteClient()
        client.receive(.hello(RideRemoteHello()))
        client.receive(.setup(ride.remoteSetup))
        client.receive(app.rideRemoteMessage)
        if let course = client.course, let position = client.status?.position {
            let frame = MinimapFrame.nearby(route: course.route, distance: course.local(position), style: .companion,
                                            size: CGSize(width: 1, height: 1))
            MinimapTiles.prepare(x: frame.centerX, y: frame.centerY, ring: RideMinimap.Style.companion.tileRing)
        }
        let view = RideRemoteView(status: client.status, course: client.course, macVersion: client.macVersion, send: { _ in }, close: {})
        // A hosting view, not ImageRenderer: that leaves navigation stacks and scroll views blank.
        let host = NSHostingView(rootView: view.environment(\.colorScheme, .light).environment(\.glassAsMaterial, true)
            .dynamicTypeSize(typeSize))
        host.frame = CGRect(x: 0, y: 0, width: 393, height: height)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now.addingTimeInterval(0.5))
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try SnapshotWriter.save(try #require(bitmap.cgImage), name: name)
    }
}
