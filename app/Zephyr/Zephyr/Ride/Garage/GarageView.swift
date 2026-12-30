// Ride/Garage/GarageView.swift
// Zephyr
//
// The Garage: the rider's body, skin, hair, kit, helmet, glasses and bike for Zephyr Ride, with the rider turning on
// a live 3D stage as they change. Each choice saves straight to the profile, which syncs. Levels unlock kits, paints,
// lenses and wheels; what the rider already wears stays theirs.

import RealityKit
import SwiftUI
import ZephyrKit

struct GarageView: View {
    @Environment(AppSession.self) private var app

    private var look: RiderLook { app.training.profile.riderLook }
    private var level: Int { app.training.progression.level.number }

    var body: some View {
        Group {
            #if os(iOS)
            VStack(spacing: 0) {
                GaragePreview(look: look).frame(height: 300)
                GarageOptions(look: look, level: level, change: change)
            }
            #else
            HStack(spacing: 0) {
                Group {
                    if !RustWorld.isAvailable {
                        GaragePreview(look: look)
                    } else {
                        RustGaragePreview(look: look, islands: app.importedRoutes.islandFiles)
                    }
                }
                .frame(minWidth: 320, maxWidth: .infinity)
                GarageOptions(look: look, level: level, change: change).frame(width: 380)
            }
            #endif
        }
        .background(Theme.background)
        .navigationTitle("Garage")
    }

    private func change(_ edit: (inout RiderLook) -> Void) {
        var new = look
        edit(&new)
        Task { await app.training.updateLook(new) }
    }
}

/// The rider on the turntable: it turns slowly by itself, and dragging spins it round.
struct GaragePreview: View {
    let look: RiderLook
    @State private var stage: GarageStage?
    @State private var subscription: EventSubscription?
    @State private var dragged: CGFloat = 0

    var body: some View {
        RealityView { content in
            let stage = GarageStage(look: look)
            content.add(stage.root)
            content.camera = .virtual
            content.renderingEffects.antialiasing = .multisample4X
            subscription = content.subscribe(to: SceneEvents.Update.self) { event in
                MainActor.assumeIsolated { stage.turn(by: Float(event.deltaTime) * 0.3) }
            }
            self.stage = stage
        }
        .onChange(of: look) { stage?.dress(look) }
        .gesture(DragGesture().onChanged { drag in
            stage?.turn(by: Float(drag.translation.width - dragged) * 0.01)
            dragged = drag.translation.width
        }.onEnded { _ in dragged = 0 })
        .background(Theme.World.sky.opacity(0.35))
        .accessibilityElement()
        .accessibilityLabel("Your rider: \(look.build.title), \(look.jersey.title) \(look.design.title) kit, \(look.frame.title) bike")
    }
}

/// Every choice, grouped as a rider gets dressed: body, kit, head, bike.
struct GarageOptions: View {
    let look: RiderLook
    /// The rider's level, which decides what's unlocked.
    var level = Level.maximum
    let change: ((inout RiderLook) -> Void) -> Void

    var body: some View {
        Form {
            unlocksSection
            Section("Rider") {
                Picker("Body", selection: bind(\.build)) {
                    ForEach(RiderLook.Build.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                swatches("Skin", \.skin, Theme.World.skin, \.title)
                swatches("Hair", \.hair, Theme.World.hair, \.title)
                ChoiceCards(title: "Hair style", options: RiderLook.HairStyle.allCases, selection: hairStyle, name: \.title)
            }
            Section("Kit") {
                Picker("Design", selection: bind(\.design)) {
                    ForEach(RiderLook.KitDesign.allCases, id: \.self) { option($0.title, .design($0), worn: look.design == $0).tag($0) }
                }
                Picker("Sponsor", selection: bind(\.sponsor)) {
                    ForEach(RiderLook.Sponsor.allCases, id: \.self) { option($0.title, .sponsor($0), worn: look.sponsor == $0).tag($0) }
                }
                swatches("Jersey", \.jersey, Theme.World.kit, \.title, lock: GarageItem.paint)
                swatches("Accent", \.accent, Theme.World.kit, \.title, lock: GarageItem.paint)
                swatches("Socks", \.socks, Theme.World.kit, \.title, lock: GarageItem.paint)
                swatches("Shoes", \.shoes, Theme.World.kit, \.title, lock: GarageItem.paint)
            }
            Section("Helmet and glasses") {
                swatches("Helmet", \.helmet, Theme.World.kit, \.title, lock: GarageItem.paint)
                swatches("Lenses", \.lens, Theme.World.lens, \.title, lock: GarageItem.lens)
            }
            Section {
                swatches("Frame", \.frame, Theme.World.kit, \.title, lock: GarageItem.paint)
                swatches("Fade", \.fade, Theme.World.kit, \.title, lock: GarageItem.paint)
                Picker("Rims", selection: bind(\.rims)) {
                    ForEach(RiderLook.Rims.allCases, id: \.self) { option($0.title, .rims($0), worn: look.rims == $0).tag($0) }
                }
                Toggle(isOn: bind(\.tanWalls)) { option("Tan walls", .tanWalls, worn: look.tanWalls) }
                    .disabled(lockedUntil(.tanWalls) != nil && !look.tanWalls)
            } header: {
                Text("Bike")
            } footer: {
                #if os(macOS)
                Text("Looks only: bodies, bikes and wheels never change your speed or the trainer, in a workout or on the road.")
                #else
                Text("Looks only: bodies, bikes and wheels never change your speed or the trainer, in a workout or on the road. "
                    + "Rides on the Mac show the kit's design, sponsor, rims and fade; this stage the colours.")
                #endif
            }
        }
        .formStyle(.grouped)
    }

    /// The style worn, the body's own until one's chosen; choosing one keeps it whatever body follows.
    private var hairStyle: Binding<RiderLook.HairStyle> {
        Binding(get: { look.wornHairStyle }, set: { style in change { $0.hairStyle = style } })
    }

    private func bind<Value>(_ path: WritableKeyPath<RiderLook, Value>) -> Binding<Value> {
        Binding(get: { look[keyPath: path] }, set: { value in change { $0[keyPath: path] = value } })
    }

    private func swatches<Value: CaseIterable & Hashable>(_ title: String, _ path: WritableKeyPath<RiderLook, Value>,
                                                          _ color: @escaping (Value) -> Color,
                                                          _ name: KeyPath<Value, String>,
                                                          lock: ((Value) -> GarageItem)? = nil) -> some View
        where Value.AllCases == [Value] {
        SwatchPicker(title: title, options: Value.allCases, selection: bind(path), color: color, name: { $0[keyPath: name] },
                     lockedUntil: { value in lock.flatMap { lockedUntil($0(value)) } })
    }

    /// The level an item unlocks at, while the rider is below it.
    private func lockedUntil(_ item: GarageItem) -> Int? {
        GarageUnlocks.isUnlocked(item, at: level) ? nil : GarageUnlocks.level(for: item)
    }

    /// A picker option, marked with its level and not selectable while locked (unless it's already worn).
    private func option(_ title: String, _ item: GarageItem, worn: Bool) -> some View {
        let locked = worn ? nil : lockedUntil(item)
        return Group {
            if let locked {
                Label("\(title), level \(locked)", systemImage: "lock.fill")
            } else {
                Text(title)
            }
        }
        .selectionDisabled(locked != nil)
    }

    /// Where the rider's level has got them, and the next thing it unlocks.
    private var unlocksSection: some View {
        let count = GarageUnlocks.count(at: level)
        return Section {
            LabeledContent("Level \(level)", value: "\(count.unlocked) of \(count.total) unlocked")
                .font(.rowTitle)
            if let next = GarageUnlocks.next(after: level) {
                Label("Next: \(next.item.title) at level \(next.level)", systemImage: "lock.open")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
            }
        } footer: {
            Text("XP from training unlocks kits, paints, lenses and wheels. Riding the plan as planned earns the most.")
        }
    }
}

#Preview("Garage") {
    NavigationStack { GarageView() }
        .environment(AppSession.preview())
        .frame(width: 900, height: 700)
}

#Preview("Garage options") {
    GarageOptions(look: RiderLook(build: .woman, jersey: .orange, accent: .navy, design: .chevron, rims: .deep, tanWalls: true)) { _ in }
        .frame(width: 380, height: 900)
}

#Preview("Garage options, level 4") {
    GarageOptions(look: .standard, level: 4) { _ in }
        .frame(width: 380, height: 900)
}
