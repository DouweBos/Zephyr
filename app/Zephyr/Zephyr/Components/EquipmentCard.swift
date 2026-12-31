// Components/EquipmentCard.swift
// Zephyr
//
// One frame, wheelset or shop kit in the Garage: its name and kind, aero and weight stars with the real numbers in its
// help, and whether it's ridden, owned or for sale; a staged frame adds its stage and the kilometres to the next.

import SwiftUI
import ZephyrKit

struct EquipmentCard: View {
    let item: GarageShop.Item
    var riding = false
    /// Why it can't be bought now ("Level 10", "3,200 more drops", no connection), nil when it can.
    var refusal: String?
    var ride: () -> Void = {}
    var buy: () async -> String? = { nil }
    @State private var buying = false
    @State private var failure: String?

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.name).font(.rowTitle).foregroundStyle(Theme.textPrimary)
                    Text(item.kind).font(.caption).foregroundStyle(Theme.textSecondary)
                }
                Spacer()
                status
            }
            if let aero = item.aeroStars, let weight = item.weightStars {
                StarRating(title: "Aero", stars: aero)
                StarRating(title: "Weight", stars: weight)
            }
            if let stage = item.stage, item.owned { stageView(stage) }
            if let failure {
                Text(failure).font(.caption).foregroundStyle(Theme.danger)
            }
        }
        .padding(Theme.Spacing.md)
        .background(riding ? Theme.selectionFill : Theme.subtleFill, in: RoundedRectangle(cornerRadius: Theme.Radius.tile))
        .overlay(RoundedRectangle(cornerRadius: Theme.Radius.tile)
            .strokeBorder(riding ? Theme.accent : Theme.border, lineWidth: riding ? 2 : 1))
        .contentShape(RoundedRectangle(cornerRadius: Theme.Radius.tile))
        .onTapGesture { if item.owned && !riding { ride() } }
        .help(numbers)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(accessibilityText)
        .accessibilityAddTraits(riding ? .isSelected : [])
        .accessibilityAction(named: "Ride it") { if item.owned { ride() } }
    }

    @ViewBuilder private var status: some View {
        if riding {
            Label("Riding", systemImage: "checkmark.circle.fill").font(.caption).foregroundStyle(Theme.accent)
        } else if item.owned {
            Text("Owned").font(.caption).foregroundStyle(Theme.textSecondary)
        } else {
            VStack(alignment: .trailing, spacing: 2) {
                Button {
                    Task {
                        buying = true
                        failure = await buy()
                        buying = false
                    }
                } label: {
                    if buying {
                        ProgressView().controlSize(.small)
                    } else {
                        Label("Buy · \(item.price.formatted())", systemImage: "drop.fill").font(.caption.monospacedDigit())
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(Theme.accent)
                .controlSize(.small)
                .disabled(refusal != nil || buying)
                .accessibilityLabel("Buy \(item.name) for \(item.price.formatted()) drops")
                if let refusal { Text(refusal).font(.caption2).foregroundStyle(Theme.textSecondary) }
            }
        }
    }

    private func stageView(_ stage: GarageShop.Stage) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.xs) {
            HStack {
                Text("Stage \(stage.number)/\(stage.of)").font(.caption.weight(.semibold))
                Spacer()
                if let next = stage.nextKm {
                    Text("\(Int(stage.km))/\(Int(next)) km").font(.monoCaption).foregroundStyle(Theme.textSecondary)
                }
            }
            ProgressView(value: stage.nextKm.map { min(stage.km, $0) } ?? 1, total: stage.nextKm ?? 1).tint(Theme.accent)
            Text(stage.next.map { "Next: \($0)" } ?? "Fully upgraded").font(.caption).foregroundStyle(Theme.textSecondary)
        }
    }

    /// The real numbers behind the stars.
    private var numbers: String {
        guard let cda = item.cdaDelta, let kg = item.kg else { return "\(item.name): \(item.kind)" }
        let drag = cda == 0 ? "±0.000" : (cda < 0 ? "−" : "+") + String(format: "%.3f", abs(cda))
        return "\(drag) m² CdA · \(String(format: "%.2f", kg)) kg"
    }

    private var accessibilityText: String {
        var parts = ["\(item.name), \(item.kind)"]
        if let aero = item.aeroStars, let weight = item.weightStars, let kg = item.kg {
            let drag = numbers.components(separatedBy: " · ").first ?? ""
            parts.append("aero \(aero.formatted()) of 5 stars, \(drag); weight \(weight.formatted()) of 5 stars, \(String(format: "%.2f", kg)) kg")
        }
        if let stage = item.stage, item.owned { parts.append("stage \(stage.number) of \(stage.of)") }
        parts.append(riding ? "riding" : item.owned ? "owned" : "\(item.price.formatted()) drops")
        return parts.joined(separator: ", ")
    }
}

#Preview("Equipment card") {
    let shop = GarageShop.preview
    VStack(spacing: Theme.Spacing.sm) {
        EquipmentCard(item: shop.item("gale")!, riding: true)
        EquipmentCard(item: shop.item("ascent")!, refusal: "Level 6")
        EquipmentCard(item: shop.item("deep80")!, refusal: "3,150 more drops")
        EquipmentCard(item: shop.item("carbon50")!)
    }
    .padding()
    .frame(width: 360)
}
