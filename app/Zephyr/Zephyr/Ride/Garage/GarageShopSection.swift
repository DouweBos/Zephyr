// Ride/Garage/GarageShopSection.swift
// Zephyr
//
// The Garage's drops and shop, as the server answers them: the balance, a card per frame and wheelset with its stars
// and stage, and the shop's kit. Owned items are ridden with a tap; the rest are bought with drops (spec/engine/equipment.md).

import SwiftUI
import ZephyrKit

/// The drop balance, first in the Garage's form.
struct GarageDropsRow: View {
    let drops: GarageShop.Drops

    var body: some View {
        LabeledContent {
            Text(drops.balance.formatted()).font(.metricSmall).foregroundStyle(Theme.textPrimary)
        } label: {
            Label("Drops", systemImage: "drop.fill").font(.rowTitle).foregroundStyle(Theme.accent)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(drops.balance.formatted()) drops")
    }
}

/// The frame and wheels sections, and the shop's kit.
struct GarageShopSections: View {
    let look: RiderLook
    let shop: GarageShop
    let level: Int
    /// Whether a purchase can reach the server now.
    var canBuy = true
    let change: ((inout RiderLook) -> Void) -> Void
    var buy: (GarageShop.Item) async -> String? = { _ in nil }

    var body: some View {
        let ridden = shop.ridden(look)
        Section {
            cards(shop.frames, ridden: ridden?.frame.id)
        } header: {
            Text("Frame")
        } footer: {
            Text("Frames and wheels change your speed in the world, never the trainer's resistance. "
                + "Staged frames upgrade with the kilometres you ride on them.")
        }
        Section("Wheels") { cards(shop.wheels, ridden: ridden?.wheels.id) }
        if !shop.kit.isEmpty {
            Section {
                cards(shop.kit, ridden: nil)
            } header: {
                Text("Shop kit")
            } footer: {
                Text("Drops are earned by riding in Zephyr Ride: 20 a km and 2 a metre climbed.")
            }
        }
    }

    private func cards(_ items: [GarageShop.Item], ridden: String?) -> some View {
        ForEach(items) { item in
            let refusal = canBuy ? shop.refusal(item, level: level) : TrainingStore.buyingNeedsConnection
            EquipmentCard(item: item, riding: item.id == ridden, refusal: refusal, ride: { ride(item) }, buy: { await purchase(item) })
                .listRowSeparator(.hidden)
        }
    }

    /// Rides an owned frame or wheelset from the next ride; a wheelset sets the rims' depth, a shop kit the design.
    private func ride(_ item: GarageShop.Item) {
        change { look in
            switch item.slot {
            case .frame: look.bike = item.id
            case .wheels:
                look.wheels = item.id
                if let rims = item.rims { look.rims = rims }
            case .kit: if let design = item.design { look.design = design }
            }
        }
    }

    private func purchase(_ item: GarageShop.Item) async -> String? {
        let refusal = await buy(item)
        if refusal == nil { ride(item) }
        return refusal
    }
}

#Preview("Garage shop") {
    Form {
        Section { GarageDropsRow(drops: GarageShop.preview.drops) }
        GarageShopSections(look: RiderLook(bike: "gale"), shop: .preview, level: 8) { _ in }
    }
    .formStyle(.grouped)
    .frame(width: 380, height: 1100)
}
