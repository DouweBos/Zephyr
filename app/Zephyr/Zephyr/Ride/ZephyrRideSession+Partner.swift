// Ride/ZephyrRideSession+Partner.swift
// Zephyr
//
// Pace partners mid-ride: which ones can be picked from the controls or the phone, and changing to one.

import Foundation
import ZephyrKit

extension ZephyrRideSession {
    /// Zone partners can be changed mid-ride; a steady session's partner holds its target, so it stays.
    var canChangePartner: Bool { phase != .finished && !partnerIsSessionTarget }

    /// One partner for each of your zones, at your FTP and weight.
    var partnersOnOffer: [PacePartner] { PacePartner.partners(ftp: ftp, kg: profile.weightKg) }

    /// Rides with `partner` from now: they come up alongside on the wheel ahead and the group re-forms behind them.
    /// The trainer is untouched: in ERG the workout still holds its target, riding free the road still sets it.
    func changePartner(to pace: PacePartner.Pace) {
        guard canChangePartner, let partner = partnersOnOffer.first(where: { $0.pace == pace }) else { return }
        group.changePartner(to: partner)
        partnerChoice = partner
        self.partner = group.partnerStatus
        standings = group.standings()
    }
}
