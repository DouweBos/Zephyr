// Ride/ZephyrRideSession+Partner.swift
// Zephyr
//
// Pace partners mid-ride: changing to one of those on offer from the controls or the phone.

import Foundation
import ZephyrKit

extension ZephyrRideSession {
    /// Rides with `pace`'s partner from now: they come up alongside on the wheel ahead and the group re-forms behind them.
    /// The trainer is untouched: in ERG the workout still holds its target, riding free the road still sets it.
    func changePartner(to pace: PacePartner.Pace) {
        guard canChangePartner, let partner = partnersOnOffer.first(where: { $0.pace == pace }) else { return }
        partnerChoice = partner
        command(["do": "partner", "pace": pace.rawValue])
    }
}
