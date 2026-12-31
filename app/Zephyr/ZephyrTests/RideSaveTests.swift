import AppKit
import CoreGraphics
import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// The summary's save step, the server's report on the ride and the engine's power distribution.
@MainActor
@Suite(.serialized)
struct RideSaveTests {
    private func finishedRide(_ app: AppSession, power: Double = 200, ticks: Int = 1_200) throws -> ZephyrRideSession {
        let trainer = try #require(app.trainer as? MockTrainer)
        app.startZephyrRide(route: try #require(EngineRoutes.route(id: "polder-loop")))
        let ride = try #require(app.zephyrRide)
        ride.worldLoading(.ready)
        trainer.simulate(power: power)
        ride.start()
        for _ in 1...ticks { ride.tick(dt: 0.1) }
        return ride
    }

    /// A still as Zephyr World would write it.
    private func still(_ ride: ZephyrRideSession, _ kind: RideMoment.Kind, _ caption: String) throws {
        let moment = RideMoment(kind: kind, caption: caption, second: ride.seconds, distance: ride.distance)
        ride.gallery.take(moment, keeping: ride.gallery.stills.map(\.moment) + [moment])
        let context = try #require(CGContext(data: nil, width: 64, height: 36, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        for request in ride.gallery.takeRequests() {
            try FileManager.default.createDirectory(at: request.file.deletingLastPathComponent(), withIntermediateDirectories: true)
            let image = try #require(context.makeImage())
            try #require(RideGallery.jpeg(image, quality: 0.8)).write(to: request.file)
            ride.gallery.written(request.id, ok: true)
        }
    }

    @Test func aFinishedRideWaitsForSaveAndGoesUpWithItsTitleVisibilityAndStills() async throws {
        let transport = FITTransport()
        let app = AppSession.mock(signedIn: true) { transport.forwarding($0) }
        let ride = try finishedRide(app)
        try still(ride, .scenic, "Over the polder")
        try still(ride, .manual, "Your photo")
        ride.finish()
        let activity = try #require(ride.savedActivity)
        let save = try #require(app.rideSave)
        #expect(app.lastRideUpload == .unsaved)
        #expect(save.title == "Polder Loop in Aeolia")
        #expect(app.rideUpload == nil)
        #expect(!transport.putActivityIDs.contains(activity.id))
        #expect(!app.training.activities.contains { $0.id == activity.id })

        save.setTitle("Windy polder spin")
        save.setVisibility(.private)
        let dropped = try #require(ride.gallery.stills.first { $0.moment.kind == .manual })
        save.toggle(dropped)
        app.saveRide()
        #expect(app.rideSave == nil)
        await app.rideUpload?.value
        #expect(transport.putActivityIDs.contains(activity.id))
        let saved = try #require(app.training.activities.first { $0.id == activity.id })
        #expect(saved.name == "Windy polder spin")
        #expect(saved.visibility == .private)
        #expect(saved.stills?.map(\.caption) == ["Over the polder"])
        #expect(ride.gallery.stills.map(\.moment.caption) == ["Over the polder"])
        #expect(!FileManager.default.fileExists(atPath: dropped.file.path))
        let named = try #require(ride.savedActivity)
        #expect(FITFile(activity: named, data: Data()).fileName.hasSuffix(" Windy polder spin.fit"))
        #expect(app.lastRideUpload == .saved)
    }

    @Test func discardThrowsTheRideAwayAndClosingSavesIt() async throws {
        let app = AppSession.mock(signedIn: true)
        let ride = try finishedRide(app)
        try still(ride, .scenic, "Over the polder")
        ride.finish()
        let id = try #require(ride.savedActivity?.id)
        let folder = ride.gallery.folder
        app.rideSave?.askToDiscard()
        #expect(app.rideSave?.confirmsDiscard == true)
        app.discardRide()
        #expect(app.zephyrRide == nil)
        #expect(app.rideUpload == nil)
        #expect(!app.training.activities.contains { $0.id == id })
        #expect(!FileManager.default.fileExists(atPath: folder.path))

        let next = try finishedRide(app)
        next.finish()
        let kept = try #require(next.savedActivity?.id)
        app.closeZephyrRide()
        await app.rideUpload?.value
        #expect(app.training.activities.first { $0.id == kept }?.name == "Polder Loop in Aeolia")
    }

    @Test func theReportComesFromTheServerBeforeSaving() async throws {
        let app = AppSession.mock(signedIn: true)
        let ride = try finishedRide(app, power: 230, ticks: 6_000)
        ride.finish()
        #expect(app.lastRideReport == .loading)
        await app.rideReportTask?.value
        let report = try #require(app.lastRideReport.report)
        let activity = try #require(ride.savedActivity)
        #expect(!app.training.activities.contains { $0.id == activity.id })
        #expect(report.week?.rideTSS == activity.tss)
        #expect((report.week?.doneTSS ?? 0) >= (activity.tss ?? 0))
        #expect(report.form.after.fatigue > report.form.before.fatigue)
        #expect(report.bests.windowDays == 90)
        #expect(report.bests.durations.map(\.seconds) == [5, 60, 300, 1_200])
        #expect(report.bests.durations.first?.ride == activity.meanMax?[5])

        let offline = AppSession.mock(signedIn: false)
        try finishedRide(offline).finish()
        await offline.rideReportTask?.value
        #expect(offline.lastRideReport == .unavailable)
    }

    @Test func thePowerDistributionComesFromTheEngine() throws {
        let app = AppSession.mock(signedIn: true)
        let ride = try finishedRide(app, power: 210)
        ride.finish()
        let histogram = try #require(ride.powerHistogram)
        #expect(histogram.binWatts == 25)
        #expect(histogram.seconds.reduce(0, +) == ride.savedActivity?.streams?.power?.count)
        // Steady at 210 W: almost every second in the 200–225 W band.
        let band = histogram.seconds.indices.max { histogram.seconds[$0] < histogram.seconds[$1] }
        #expect(band == 8)
    }

    @Test func theCompanionSaysTheRideWaitsForSave() async throws {
        let app = AppSession.mock(signedIn: true)
        let ride = try finishedRide(app)
        ride.finish()
        await app.rideReportTask?.value
        let waiting = app.remoteSummary(ride)
        #expect(waiting.awaitsSave == true)
        #expect(waiting.title == "Polder Loop in Aeolia")
        #expect(waiting.formLine?.contains("→") == true)
        #expect(waiting.weekLine?.contains("TSS this week") == true)
        app.saveRide()
        #expect(app.remoteSummary(ride).awaitsSave == false)
    }

    #if os(macOS)
    @Test func theSaveStepAndReportRender() throws {
        let app = AppSession.mock(signedIn: true)
        let ride = try finishedRide(app, power: 230, ticks: 3_000)
        try still(ride, .scenic, "Over the polder")
        try still(ride, .manual, "Your photo")
        ride.finish()
        let save = try #require(app.rideSave)
        save.toggle(try #require(ride.gallery.stills.last))
        let views: [String: AnyView] = [
            "ride-summary-save": AnyView(RideSaveCard(save: save, stills: ride.gallery.stills, onSave: {}, onDiscard: {})),
            "ride-summary-report": AnyView(VStack(spacing: Theme.Spacing.lg) {
                RideWeekFormCard(state: .ready(.preview))
                RidePowerCard(rideBests: ride.savedActivity?.meanMax ?? [:], report: .preview, histogram: ride.powerHistogram, ftp: ride.ftp)
            })
        ]
        for (name, view) in views {
            let host = NSHostingView(rootView: view.padding().frame(width: 860).background(Theme.surface).environment(\.colorScheme, .dark))
            host.frame = CGRect(origin: .zero, size: CGSize(width: 860, height: name == "ride-summary-save" ? 280 : 560))
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: .now.addingTimeInterval(0.3))
            let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
            host.cacheDisplay(in: host.bounds, to: bitmap)
            try SnapshotWriter.save(try #require(bitmap.cgImage), name: name)
        }
    }
    #endif
}
