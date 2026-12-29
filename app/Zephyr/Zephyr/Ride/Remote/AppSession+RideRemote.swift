// Ride/Remote/AppSession+RideRemote.swift
// Zephyr
//
// The iPhone companion's two ends: the Mac hosts while Zephyr is open, awake and signed in, the phone looks for it while
// in the foreground.

import Foundation
import ZephyrKit

extension AppSession {
    func hostRideRemote() {
        rideRemoteHost.status = { [weak self] in self?.rideRemoteMessage ?? .idle }
        rideRemoteHost.perform = { [weak self] command in self?.performRideRemote(command) }
        rideRemoteHost.setup = { [weak self] in self?.zephyrRide?.remoteSetup }
        rideRemoteHost.riderID = { [weak self] in self?.rider?.id }
        #if os(macOS)
        rideRemoteHost.assistant = { [weak self] request, phone in self?.handleAssistantRemote(request, from: phone) }
        rideRemoteHost.assistantTick = { [weak self] in self?.madeAssistant?.remote.tick() }
        rideRemoteHost.phoneLeft = { [weak self] phone in self?.madeAssistant?.remote.phoneLeft(phone) }
        #endif
        // The test host never advertises: its sessions come and go by the hundred.
        if !LaunchOptions.hostsTests { rideRemoteHost.start() }
    }

    /// The Mac advertises the companion's link whenever Zephyr is open, awake and signed in, ride or not, so the
    /// iPhone's assistant reaches it too; with no ride it says idle.
    var hostsRideRemote: Bool { isSignedIn && macIsAwake }

    func updateRideRemoteHosting() {
        #if os(macOS)
        if hostsRideRemote { hostRideRemote() } else { stopHostingRideRemote() }
        #endif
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
        if ride.phase == .finished { status.summary = Self.remoteSummary(ride) }
        status.riderID = rider?.id
        // Named only on a Mac several riders share, where it's worth saying who's on the bike.
        if sharesMacWithRiders { status.riderName = rider?.profile.displayName }
        return .status(status)
    }

    /// The finished ride as the Mac's summary shows it: saved with its numbers, or too short to keep.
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
        companionActivity.endKeepAlive()
        rideRemoteClient.start()
    }

    /// Off to the background: a ride on the lock screen keeps the link while iOS allows, so it stays current a while.
    func rideRemoteWentToBackground() {
        companionActivity.keepAlive { [weak self] in self?.suspendRideRemote() }
    }

    /// The companion comes up once for each ride the Mac opens, and goes when the ride does.
    func companionRideChanged(to id: String?) {
        guard let id else { return showsRideRemote = false }
        guard id != companionRideShown, ride == nil else { return }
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

    func closeRideRemote() {
        showsRideRemote = false
    }

    func sendRideRemote(_ command: RideRemoteCommand) {
        rideRemoteClient.send(command)
    }
}
