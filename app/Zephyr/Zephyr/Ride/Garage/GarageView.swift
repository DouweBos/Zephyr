// Ride/Garage/GarageView.swift
// Zephyr
//
// The Garage: the rider's body, skin, hair, kit, helmet, glasses and bike for Zephyr Ride, with the rider turning on
// a live 3D stage as they change. Each choice saves straight to the profile, which syncs.

import RealityKit
import SwiftUI
import ZephyrKit

struct GarageView: View {
    @Environment(AppSession.self) private var app
    @Environment(\.horizontalSizeClass) private var sizeClass

    private var look: RiderLook { app.training.profile.riderLook }

    var body: some View {
        Group {
            if sizeClass == .compact {
                VStack(spacing: 0) {
                    GaragePreview(look: look).frame(height: 300)
                    GarageOptions(look: look, change: change)
                }
            } else {
                HStack(spacing: 0) {
                    GaragePreview(look: look).frame(minWidth: 320, maxWidth: .infinity)
                    GarageOptions(look: look, change: change).frame(width: 380)
                }
            }
        }
        .background(Theme.background)
        .navigationTitle("Garage")
    }

    private func change(_ edit: (inout RiderLook) -> Void) {
        var new = look
        edit(&new)
        app.training.updateLook(new)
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
    let change: ((inout RiderLook) -> Void) -> Void

    var body: some View {
        Form {
            Section("Rider") {
                Picker("Body", selection: bind(\.build)) {
                    ForEach(RiderLook.Build.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                swatches("Skin", \.skin, Theme.World.skin, \.title)
                swatches("Hair", \.hair, Theme.World.hair, \.title)
            }
            Section("Kit") {
                Picker("Design", selection: bind(\.design)) {
                    ForEach(RiderLook.KitDesign.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Picker("Sponsor", selection: bind(\.sponsor)) {
                    ForEach(RiderLook.Sponsor.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                swatches("Jersey", \.jersey, Theme.World.kit, \.title)
                swatches("Accent", \.accent, Theme.World.kit, \.title)
                swatches("Socks", \.socks, Theme.World.kit, \.title)
                swatches("Shoes", \.shoes, Theme.World.kit, \.title)
            }
            Section("Helmet and glasses") {
                swatches("Helmet", \.helmet, Theme.World.kit, \.title)
                swatches("Lenses", \.lens, Theme.World.lens, \.title)
            }
            Section {
                swatches("Frame", \.frame, Theme.World.kit, \.title)
                swatches("Fade", \.fade, Theme.World.kit, \.title)
                Picker("Rims", selection: bind(\.rims)) {
                    ForEach(RiderLook.Rims.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Toggle("Tan walls", isOn: bind(\.tanWalls))
            } header: {
                Text("Bike")
            } footer: {
                Text("Looks only: bodies, bikes and wheels never change your speed or the trainer, in a workout or on the road. "
                    + "Zephyr World shows the kit's design, sponsor, rims and fade; the built-in world the colours.")
            }
        }
        .formStyle(.grouped)
    }

    private func bind<Value>(_ path: WritableKeyPath<RiderLook, Value>) -> Binding<Value> {
        Binding(get: { look[keyPath: path] }, set: { value in change { $0[keyPath: path] = value } })
    }

    private func swatches<Value: CaseIterable & Hashable>(_ title: String, _ path: WritableKeyPath<RiderLook, Value>,
                                                          _ color: @escaping (Value) -> Color,
                                                          _ name: KeyPath<Value, String>) -> some View
        where Value.AllCases == [Value] {
        SwatchPicker(title: title, options: Value.allCases, selection: bind(path), color: color, name: { $0[keyPath: name] })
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
