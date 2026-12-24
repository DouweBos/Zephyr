// Temporary until each screen lands.
import SwiftUI

struct PlanView: View { var body: some View { Text("Plan") } }
struct ProgressScreen: View { var body: some View { Text("Progress") } }
struct LibraryView: View { var body: some View { Text("Library") } }
struct ConnectionsView: View { var body: some View { Text("Connections") } }
struct RemoteView: View { var body: some View { Text("Remote") } }
struct SettingsView: View { var body: some View { Text("Settings") } }
struct SignInView: View { var body: some View { Text("Sign in") } }
struct OnboardingView: View { var body: some View { Text("Onboarding") } }
struct StrengthSessionView: View { let target: AppSession.StrengthSessionTarget; var body: some View { Text("Strength") } }
struct IndoorRideView: View { let ride: RideViewModel; var body: some View { Text("Ride") } }
