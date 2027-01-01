// Ride/Remote/AppSession+RideRemote.swift
// Zephyr
//
// The iPhone companion's two ends: the Mac hosts while Zephyr is open, awake and signed in; an iPhone or iPad hosts
// while it rides itself and otherwise looks for a host while in the foreground.

import Foundation
import ZephyrKit

extension AppSession {
    func hostRideRemote() {
        rideRemoteHost.status = { [weak self] in self?.rideRemoteMessage ?? .idle }
        rideRemoteHost.perform = { [weak self] command in self?.performRideRemote(command) }
        rideRemoteHost.setup = { [weak self] in self?.zephyrRide?.remoteSetup }
        rideRemoteHost.riderID = { [weak self] in self?.rider?.id }
        rideRemoteHost.onTick = { [weak self] in
            #if os(macOS)
            self?.madeAssistant?.remote.tick()
            #endif
            self?.pushCompanionWhileAway()
        }
        #if os(macOS)
        rideRemoteHost.assistant = { [weak self] request, phone in self?.handleAssistantRemote(request, from: phone) }
        rideRemoteHost.phoneLeft = { [weak self] phone in self?.madeAssistant?.remote.phoneLeft(phone) }
        #endif
        // The test host never advertises: its sessions come and go by the hundred.
        if !LaunchOptions.hostsTests { rideRemoteHost.start() }
    }

    /// The Mac advertises the companion's link whenever Zephyr is open, awake and signed in, ride or not, so the
    /// iPhone's assistant reaches it too; with no ride it says idle. An iPhone or iPad hosts only while it rides.
    var hostsRideRemote: Bool { rideRemoteRole == .host }

    var rideRemoteRole: RideRemoteRole {
        RideRemoteRole(isMac: device == .mac, signedIn: isSignedIn, awake: macIsAwake,
                              riding: ridesOnThisDevice || launchRidePending)
    }

    /// With the rider's phone off the link (locked, out of Wi-Fi), its Live Activity is kept current through the
    /// Worker; back on the link, the phone updates it itself.
    func pushCompanionWhileAway(now: Date = .now) {
        guard let token = rideRemoteHost.activityToken else { return }
        guard rideRemoteHost.phones == 0, case .status(let status) = rideRemoteMessage else { return rideRemoteHost.companionPush.reset() }
        guard let push = rideRemoteHost.companionPush.next(CompanionLiveState(status: status, now: now), now: now) else { return }
        if case .end = push { rideRemoteHost.activityToken = nil }
        Task { [weak self] in
            guard let self, await !self.account.pushCompanion(token: token, push, now: now),
                  self.rideRemoteHost.activityToken == token else { return }
            self.rideRemoteHost.activityToken = nil
        }
    }

    /// Only the device that's riding hosts, and a device that's riding is never a companion.
    func updateRideRemoteHosting() {
        switch rideRemoteRole {
        case .host:
            rideRemoteClient.stop()
            showsRideRemote = false
            hostRideRemote()
        case .companion:
            stopHostingRideRemote()
            #if os(iOS)
            if isInForeground { rideRemoteClient.start() }
            #endif
        case .none:
            stopHostingRideRemote()
        }
    }

    /// The phone's Live Activity got its push token: the Worker learns it's this rider's, and the Mac hears it in hello.
    func companionPushTokenIssued(_ token: String) {
        rideRemoteClient.activityToken = token
        Task { await account.registerPushToken(token, kind: .activity) }
    }

    func macAwakeChanged(_ awake: Bool) {
        macIsAwake = awake
        updateRideRemoteHosting()
    }

    #if os(macOS)
    func handleAssistantRemote(_ request: AssistantRemoteRequest, from phone: ObjectIdentifier) {
        let relay = assistant.remote
        relay.send = { [weak self] event, phone in self?.rideRemoteHost.sendAssistant(event, to: phone) }
        relay.handle(request, from: phone)
    }
    #endif

    var rideRemoteMessage: RideRemoteMessage {
        guard let ride = zephyrRide else { return .idle }
        var status = ride.remoteStatus
        // Riding free, the phone can start today's planned ride from here, as the controls can.
        if !ride.isRidingWorkout, ride.phase != .finished { status.todaysWorkout = todaysRideToStart?.template.name }
        // The phone's toast for a level-up or a badge, once the ride is saved.
        if ride.phase == .finished, ride.savedActivity != nil { status.progress = lastRideProgress }
        if ride.phase == .finished { status.summary = remoteSummary(ride) }
        status.riderID = rider?.id
        status.host = switch device {
        case .mac: .mac
        case .pad: .iPad
        case .phone: .iPhone
        }
        // Named only on a Mac several riders share, where it's worth saying who's on the bike.
        if sharesMacWithRiders { status.riderName = rider?.profile.displayName }
        return .status(status)
    }

    /// The finished ride as the Mac's summary shows it: saved with its numbers, or too short to keep.
    func remoteSummary(_ ride: ZephyrRideSession) -> RideRemoteStatus.Summary {
        var summary = Self.remoteSummary(ride)
        guard summary.isSaved else { return summary }
        summary.awaitsSave = rideSave != nil
        summary.title = rideSave?.savedTitle ?? ride.savedActivity?.name
        if let report = lastRideReport.report {
            summary.weekLine = Self.weekLine(report)
            summary.formLine = "\(report.form.before.state.title) → \(report.form.after.state.title)"
        }
        return summary
    }

    /// The week's load and the streak in a line, for the companion.
    static func weekLine(_ report: RideReport) -> String {
        let weeks = report.streak.weeks == 1 ? "1 week" : "\(report.streak.weeks) weeks"
        let streak = report.streak.weeks > 0 ? "\(weeks) on plan" : nil
        let load = report.week.map { "\(Int($0.doneTSS.rounded())) of \(Int($0.plannedTSS.rounded())) TSS this week" }
        return [load, streak].compactMap { $0 }.joined(separator: " · ")
    }

    static func remoteSummary(_ ride: ZephyrRideSession) -> RideRemoteStatus.Summary {
        guard let activity = ride.savedActivity else { return .init(isSaved: false) }
        let planLine = ride.plannedSession.map {
            RideSummaryCard.planLine($0.title, cutShort: RideSummaryCard.isCutShort(activity, for: $0))
        }
        var summary = RideRemoteStatus.Summary(isSaved: true, durationSec: activity.durationSec, distanceM: activity.distanceM ?? 0,
                                               climbedM: activity.elevationM ?? 0, tss: activity.tss,
                                               normalizedPower: activity.normalizedPower, planLine: planLine,
                                               eventResult: activity.eventResult)
        let stills = ride.gallery.phoneStills
        summary.gallery = stills.isEmpty ? nil : stills
        return summary
    }

    func performRideRemote(_ command: RideRemoteCommand) {
        if command == .startTodaysWorkout, let today = todaysRideToStart {
            startWorkoutInRide(today.template, session: today.session)
        } else if case .startWorkout(let id) = command {
            guard let template = WorkoutLibrary.template(id: id) else { return }
            // Only today's planned ride completes today's session.
            let today = todaysRideToStart.flatMap { $0.template.id == id ? $0.session : nil }
            startWorkoutInRide(template, session: today)
        } else {
            zephyrRide?.perform(command)
        }
    }

    func stopHostingRideRemote() {
        rideRemoteHost.stop()
    }

    func findRideRemote() {
        isInForeground = true
        companionActivity.endKeepAlive()
        updateRideRemoteHosting()
    }

    /// Off to the background: a ride on the lock screen keeps the link while iOS allows, so it stays current a while.
    func rideRemoteWentToBackground() {
        isInForeground = false
        guard rideRemoteRole == .companion else { return }
        companionActivity.keepAlive { [weak self] in self?.suspendRideRemote() }
    }

    /// The companion comes up once for each ride the Mac opens, and goes when the ride does.
    func companionRideChanged(to id: String?) {
        guard let id else { return showsRideRemote = false }
        guard id != companionRideShown, rideRemoteRole == .companion else { return }
        companionRideShown = id
        showsRideRemote = true
    }

    /// In the background the link goes; the companion holds the ride until the phone is back and has caught up.
    func suspendRideRemote() {
        rideRemoteClient.suspend()
    }

    func openRideRemote() {
        showsRideRemote = true
    }

    /// This iPhone, iPad or Mac is riding itself: then it's the rider's own device, never a Mac ride's companion.
    var ridesOnThisDevice: Bool { ride != nil || zephyrRide != nil || zephyrRideStarting != nil }

    /// The banner offering a Mac's ride: only while the companion is closed and this device isn't riding.
    var offersRideRemote: Bool { rideRemoteClient.status != nil && !showsRideRemote && rideRemoteRole == .companion }

    /// A ride on this iPhone or iPad shows on its own lock screen as a Mac's does through the companion; nil ends it.
    func showOwnRideActivity() {
        guard case .status(let status) = rideRemoteMessage else { return companionActivity.show(nil) }
        companionActivity.show(status)
    }

    func closeRideRemote() {
        showsRideRemote = false
    }

    func sendRideRemote(_ command: RideRemoteCommand) {
        rideRemoteClient.send(command)
    }
}

/// Which end of the companion's link a device is.
enum RideRemoteRole: Equatable {
    case host, companion, none

    /// The Mac hosts while awake and signed in; an iPhone or iPad hosts while it rides and is a companion otherwise.
    init(isMac: Bool, signedIn: Bool, awake: Bool, riding: Bool) {
        if isMac {
            self = signedIn && awake ? .host : .none
        } else {
            self = riding ? (signedIn ? .host : .none) : .companion
        }
    }
}
