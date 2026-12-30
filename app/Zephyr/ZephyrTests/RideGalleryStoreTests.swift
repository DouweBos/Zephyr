import CoreGraphics
import Foundation
import simd
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

@MainActor
struct RideGalleryStoreTests {
    private func scratch() -> RideGalleryStore {
        RideGalleryStore(root: FileManager.default.temporaryDirectory.appendingPathComponent("RideGalleryStoreTests-\(UUID().uuidString)"))
    }

    /// Stands in for Zephyr World writing the still.
    private func write(_ request: StillRequest) throws {
        let context = try #require(CGContext(data: nil, width: 64, height: 36, bitsPerComponent: 8, bytesPerRow: 0,
                                             space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(red: 0.3, green: 0.6, blue: 0.9, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 64, height: 36))
        let image = try #require(context.makeImage())
        try FileManager.default.createDirectory(at: request.file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try #require(RideGallery.jpeg(image, quality: 0.8)).write(to: request.file)
    }

    @Test func aSavedRidesGalleryIsFoundByItsActivity() throws {
        let store = scratch()
        defer { try? FileManager.default.removeItem(at: store.root) }
        let gallery = RideGallery()
        gallery.store = store
        let summit = RideMoment(kind: .summit, caption: "Col de Brise", second: 600, distance: 8000)
        gallery.take(summit, keeping: [summit])
        for request in gallery.takeRequests() {
            try write(request)
            gallery.written(request.id, ok: true)
        }
        #expect(gallery.stills.count == 1)
        #expect(gallery.stills[0].thumbnail != nil && gallery.stills[0].phoneThumbnail != nil)
        gallery.keep(for: "activity-1")
        let kept = store.stills(forActivity: "activity-1")
        #expect(kept.map(\.moment.caption) == ["Col de Brise"])
        #expect(kept.allSatisfy { FileManager.default.fileExists(atPath: $0.file.path) })
        #expect(gallery.phoneStills.count == 1)
    }

    @Test func aStillThatGaveWayWhileDrawnIsDeleted() throws {
        let store = scratch()
        defer { try? FileManager.default.removeItem(at: store.root) }
        let gallery = RideGallery()
        gallery.store = store
        // The engine takes landmarks and shots, then a milestone takes a landmark's place before it's drawn.
        var kept: [RideMoment] = []
        let moments = (0..<3).map { RideMoment(kind: .scenic, caption: "Mill \($0)", second: $0 * 100, distance: Double($0) * 3000) } +
            (0..<5).map { RideMoment(kind: .manual, caption: "Shot \($0)", second: 400 + $0 * 10, distance: 10000) }
        for moment in moments {
            kept.append(moment)
            gallery.take(moment, keeping: kept)
        }
        let drawing = gallery.takeRequests()
        #expect(drawing.count == 8)
        let finish = RideMoment(kind: .finish, caption: "Harbour race", second: 900, distance: 20000)
        gallery.take(finish, keeping: Array(kept.dropFirst()) + [finish])
        for request in drawing + gallery.takeRequests() {
            try write(request)
            gallery.written(request.id, ok: true)
        }
        #expect(gallery.stills.count == 8)
        #expect(gallery.stills.contains { $0.moment.kind == .finish })
        let files = try FileManager.default.contentsOfDirectory(atPath: gallery.folder.path).filter { $0.hasSuffix(".jpg") }
        #expect(files.count == 8, "the landmark that gave way is deleted")
        gallery.discard()
        #expect(!FileManager.default.fileExists(atPath: gallery.folder.path))
    }

    @Test func onlyTheNewestGalleriesAreKept() throws {
        let store = scratch()
        defer { try? FileManager.default.removeItem(at: store.root) }
        for k in 0..<5 {
            let folder = store.folder(for: "ride-\(k)")
            store.save(.init(activityID: k == 3 ? nil : "activity-\(k)", moments: [], files: []), in: folder)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(k) * 1000)], ofItemAtPath: folder.path)
        }
        store.prune(keeping: 3)
        let kept = store.galleries().map(\.lastPathComponent)
        #expect(kept == ["ride-4", "ride-2"], "the newest three, less the unsaved ride-3")
    }

    @Test func progressShowsTheNewestSavedRidesStills() throws {
        let store = scratch()
        defer { try? FileManager.default.removeItem(at: store.root) }
        for k in 0..<4 {
            let folder = store.folder(for: "ride-\(k)")
            let moment = RideMoment(kind: .summit, caption: "Top \(k)", second: 60, distance: 1000)
            let request = StillRequest(id: 1, moment: moment, file: folder.appendingPathComponent("1.jpg"))
            try write(request)
            store.save(.init(activityID: k == 1 ? nil : "activity-\(k)", moments: [moment], files: ["1.jpg"]), in: folder)
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: Double(k) * 1000)], ofItemAtPath: folder.path)
        }
        #expect(store.recentStills(rides: 2).map(\.activityID) == ["activity-3", "activity-2"])
        // A deleted ride's stills leave the gallery; the unsaved ride never shows.
        let shown = PastRideStill.load(from: store, activities: ["activity-3", "activity-0"])
        #expect(shown.map(\.moment.caption) == ["Top 3", "Top 0"])
        #expect(shown.allSatisfy { $0.thumbnail != nil })
        try ScreensTests.render(NavigationStack { ProgressGalleryCard(stills: shown).padding().background(Theme.background) }
                                    .environment(AppSession.mock()),
                                name: "progress-gallery", size: CGSize(width: 520, height: 260))
    }

    @Test func theScriptAndPTakeAShot() throws {
        var script = RideScript("10 snap; 20 snap now")
        #expect(script.due(at: 20) == [.snap, .snap])
        let app = AppSession.mock()
        app.startZephyrRide(route: try #require(EngineRoutes.route(id: "polder-loop")))
        let ride = try #require(app.zephyrRide)
        let store = scratch()
        defer { try? FileManager.default.removeItem(at: store.root) }
        ride.gallery.store = store
        ride.snapPhoto()
        #expect(ride.gallery.takeRequests().isEmpty, "nothing to take before the ride starts")
        ride.worldLoading(.ready)
        ride.start()
        ride.snapPhoto()
        let requests = ride.gallery.takeRequests()
        #expect(requests.map(\.moment.kind) == [.manual])
        #expect(requests.first?.moment.caption.hasPrefix("Your shot at") == true)
    }

    @Test func theCompanionTakesAShot() throws {
        let app = AppSession.mock()
        app.startZephyrRide(route: try #require(EngineRoutes.route(id: "polder-loop")))
        let ride = try #require(app.zephyrRide)
        let store = scratch()
        defer { try? FileManager.default.removeItem(at: store.root) }
        ride.gallery.store = store
        ride.worldLoading(.ready)
        ride.start()
        ride.perform(.snapPhoto)
        #expect(ride.gallery.takeRequests().map(\.moment.kind) == [.manual])
    }
}
