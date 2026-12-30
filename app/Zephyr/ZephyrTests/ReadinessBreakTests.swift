import AppKit
import Foundation
import SwiftUI
import Testing
import ZephyrKit
@testable import Zephyr

/// Checking in sick, injured or travelling from the readiness card, coming back, and what Today suggests and shows.
@MainActor
struct ReadinessBreakTests {
    @Test func aSickCheckInPausesThePlanFromTodayAndMarksTheDay() async throws {
        let app = AppSession.mock()
        let today = Calendar.training.startOfDay(for: .now)
        await app.startBreak(.sick)
        #expect(app.training.ongoingBreak?.reason == .sick)
        let week = try #require(app.training.currentWeek)
        #expect(week.sessions.filter { $0.date >= today }.allSatisfy { $0.status != .planned })
        #expect(week.sessions.contains { $0.note == "Paused while you're sick" } || week.sessions.allSatisfy { $0.date < today })
        #expect(app.training.breakDays.contains(ISO8601.day(today)))
        #expect(app.toast != nil)
        // Back the same day: it was a slip, and the plan picks up as it was.
        await app.endBreak()
        #expect(app.training.ongoingBreak == nil && app.training.profile.breaks == nil)
        #expect(app.training.currentWeek?.sessions.contains { $0.date >= today && $0.status == .planned } == true
            || app.training.currentWeek?.sessions.allSatisfy { $0.date < today } == true)
    }

    @Test func comingBackAfterDaysOffEasesTheNextDays() async throws {
        let app = AppSession.mock()
        let today = Calendar.training.startOfDay(for: .now)
        let before = app.training.upcoming.reduce(0) { $0 + $1.plannedTSS }
        await app.training.updateProfile { $0.breaks = [PlanBreak(reason: .sick, start: today.addingTimeInterval(-6 * 86_400))] }
        await app.endBreak()
        let ramp = try #require(app.training.profile.returnRamp())
        #expect(ramp.daysOff == 6)
        let eased = app.training.plan.weeks.flatMap(\.sessions).filter { $0.date >= today && ramp.share(on: $0.date) != nil }
        #expect(!eased.isEmpty && eased.allSatisfy { $0.note != nil })
        #expect(!eased.contains { $0.isKey && ramp.isEasy($0.date) })
        #expect(app.training.upcoming.reduce(0) { $0 + $1.plannedTSS } < before)
    }

    @Test func anActiveNudgeShowsAsOneLineAndWhatChangedOpensTheDay() async throws {
        let app = AppSession.mock()
        #expect(app.training.activeBias == nil)
        var bias = TrainingBias()
        bias.setAmount(1, for: .threshold)
        _ = await app.training.applyBias(bias)
        #expect(app.training.activeBias?.summary == "More threshold and sweet spot")
        app.select(.settings)
        app.showSession("abc")
        #expect(app.selectedTab == .plan && app.openSessionID == "abc")
    }

    @Test func theCardAndTodaysLinesRender() throws {
        let app = AppSession.mock()
        let today = Calendar.training.startOfDay(for: .now)
        try render(ReadinessCard(readiness: app.training.readiness, feeling: .good).padding(), "readiness-cant-train", height: 380)
        try render(ReadinessCard(readiness: app.training.readiness,
                                 spell: PlanBreak(reason: .sick, start: today.addingTimeInterval(-2 * 86_400))).padding(),
                   "readiness-away", height: 380)
        try render(ReadinessCard(readiness: nil, spell: PlanBreak(reason: .travelling, start: today)).padding(),
                   "readiness-away-no-history", height: 260)
        var bias = TrainingBias()
        bias.setAmount(1, for: .threshold)
        bias.setIntensity(1, for: .vo2max)
        bias.setUntil(today.addingTimeInterval(20 * 86_400))
        try render(ActiveNudgeLine(bias: bias).padding(), "today-nudge-line", height: 60)
        let changes = [
            PlanDayChange(date: today, before: ["VO2max 5×4"], after: ["Threshold 3×12"], sessionID: "a"),
            PlanDayChange(date: today.addingTimeInterval(2 * 86_400), before: ["Endurance 90"], after: [])
        ]
        try render(PlanChangesCard(changes: changes, notes: [], onOpen: { _ in }).padding(), "what-changed-links", height: 220)
        let move = Banner(symbol: "gauge.with.dots.needle.0percent",
                          message: "Readiness is low today. Move VO2max 5×4 to Thursday and spin easy today?", tone: .caution,
                          actionTitle: "Move it", action: {})
        let longer = Banner(symbol: "bolt.heart", message: "Feeling great and ready: make today's ride 15 minutes longer?",
                            tone: .positive, actionTitle: "Make it longer", action: {}, onDismiss: {})
        try render(VStack { move; longer }.padding(), "today-readiness-suggestions", height: 220)
        try render(Form { ComebackBreakPicker(profile: .constant({ var p = Fixtures.athlete; p.focus = .comeback; return p }())) }
            .formStyle(.grouped), "comeback-break", height: 120)
    }

    private func render(_ view: some View, _ name: String, width: CGFloat = 393, height: CGFloat) throws {
        let host = NSHostingView(rootView: view.background(Theme.background).environment(\.colorScheme, .light))
        host.frame = CGRect(x: 0, y: 0, width: width, height: height)
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: .now.addingTimeInterval(0.4))
        let bitmap = try #require(host.bitmapImageRepForCachingDisplay(in: host.bounds))
        host.cacheDisplay(in: host.bounds, to: bitmap)
        try SnapshotWriter.save(try #require(bitmap.cgImage), name: name, in: "planner")
    }
}
