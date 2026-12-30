// Components/CustomWorkoutActions.swift
// Zephyr
//
// What else a rider's own workout can do beyond riding it: go to a connected head unit or Zwift, or be deleted.

import SwiftUI
import ZephyrKit

struct CustomWorkoutActions: View {
    @Environment(AppSession.self) private var app
    let template: WorkoutTemplate
    let onDelete: () -> Void
    @State private var confirmingDelete = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Your workout").font(.headline).foregroundStyle(Theme.textPrimary)
            Text("Swap it in for a planned session from that session's detail.")
                .font(.subheadline)
                .foregroundStyle(Theme.textSecondary)
            ForEach(app.connections.workoutDestinations, id: \.providerID) { provider in
                Button {
                    Task { await send(to: provider.providerID) }
                } label: {
                    Label("Send to \(provider.providerID.name)", systemImage: "paperplane").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            #if os(macOS)
            Button {
                Task {
                    await app.connections.saveToZwiftFolder(template)
                    showMessage()
                }
            } label: {
                Label("Save to Zwift's workouts", systemImage: "folder.badge.plus").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            #endif
            Button(role: .destructive) { confirmingDelete = true } label: {
                Label("Delete workout", systemImage: "trash").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
        }
        .card()
        .confirmationDialog("Delete \(template.name)?", isPresented: $confirmingDelete) {
            Button("Delete", role: .destructive) {
                Task {
                    await app.training.deleteCustomWorkout(id: template.id)
                    onDelete()
                }
            }
        } message: {
            Text("Sessions it was swapped into go back to the plan's.")
        }
    }

    private func send(to id: ProviderID) async {
        await app.connections.send(template, to: id)
        showMessage()
    }

    private func showMessage() {
        if let message = app.connections.message {
            app.show(message)
            app.connections.dismissMessage()
        }
    }
}

#Preview("Custom workout actions") {
    let app = AppSession.preview()
    let workout = CustomWorkout(name: "Over-unders", notation: "wu10 3x(8@95, 2@108, 4@55) cd8")
    WorkoutLibrary.register([workout])
    return CustomWorkoutActions(template: workout.template!) {}
        .padding()
        .background(Theme.background)
        .environment(app)
}
