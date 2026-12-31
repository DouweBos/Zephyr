// Domain/TrainingStore+Garage.swift
// Zephyr
//
// The Garage's shop as the server answers it, the bike a ride takes from it, and buying with drops.

import Foundation
import ZephyrKit

extension TrainingStore {
    var garageShop: GarageShop? { progression.garage.shop }

    /// The frame and wheels the next ride rides, owned ones only, with their drag and mass; nil before the shop is known.
    var rideBike: RideBike? { garageShop?.rideBike(profile.riderLook) }

    static let buyingNeedsConnection = "Buying needs a connection"

    /// Buys an item of the shop; nil once bought, or the reason it wasn't.
    func buy(_ item: GarageShop.Item) async -> String? {
        guard let api, canPlan else { return Self.buyingNeedsConnection }
        do {
            take(progression.with(shop: try await api.buyGarageItem(item.id)))
            return nil
        } catch APIError.refused(let reason) {
            return reason
        } catch {
            return error is URLError ? Self.buyingNeedsConnection : error.localizedDescription
        }
    }
}
