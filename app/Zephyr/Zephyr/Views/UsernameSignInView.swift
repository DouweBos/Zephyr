// Views/UsernameSignInView.swift
// Zephyr
//
// Username and password: signing in, creating an account, and resetting a password by email.

import SwiftUI
import ZephyrKit

struct UsernameSignInFields: View {
    @Environment(AppSession.self) private var app
    @State var creating = false
    @State private var username = ""
    @State private var password = ""
    @State private var email = ""

    private var account: AccountStore { app.account }
    private var canSubmit: Bool { !username.trimmingCharacters(in: .whitespaces).isEmpty && password.count >= (creating ? 8 : 1) }

    var body: some View {
        VStack(spacing: Theme.Spacing.md) {
            TextField("Username", text: $username)
                .textContentType(.username)
                .usernameInput()
                .textFieldStyle(.roundedBorder)
            SecureField(creating ? "New password (8 or more characters)" : "Password", text: $password)
                .textContentType(creating ? .newPassword : .password)
                .textFieldStyle(.roundedBorder)
                .onSubmit(submit)
            if creating {
                TextField("Email (optional, for resetting your password)", text: $email)
                    .textContentType(.emailAddress)
                    .usernameInput()
                    #if os(iOS)
                    .keyboardType(.emailAddress)
                    #endif
                    .textFieldStyle(.roundedBorder)
            }
            Button(action: submit) {
                Text(creating ? "Create account" : "Sign in").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!canSubmit)
            HStack {
                Button(creating ? "Sign in instead" : "Create an account") {
                    creating.toggle()
                    account.clearError()
                }
                if !creating {
                    Spacer()
                    Button("Forgot password?") { Task { await account.sendPasswordResetCode(username: username) } }
                        .disabled(username.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            }
            .font(.caption)
            .buttonStyle(.borderless)
        }
    }

    private func submit() {
        guard canSubmit else { return }
        Task {
            if creating {
                await account.signUp(username: username, password: password, email: email)
            } else {
                await account.signIn(username: username, password: password)
            }
        }
    }
}

/// After Forgot password?: the code emailed to the account's address and a new password, which signs in.
struct PasswordResetEntry: View {
    @Environment(AppSession.self) private var app
    @State private var code = ""
    @State private var newPassword = ""

    var body: some View {
        VStack(spacing: Theme.Spacing.md) {
            Text("Enter the code sent to your account's email and choose a new password.")
                .font(.subheadline)
                .multilineTextAlignment(.center)
            TextField("Code", text: $code)
                .textContentType(.oneTimeCode)
                .textFieldStyle(.roundedBorder)
                .font(.metricSmall)
            SecureField("New password (8 or more characters)", text: $newPassword)
                .textContentType(.newPassword)
                .textFieldStyle(.roundedBorder)
            Button { Task { await app.account.resetPassword(code: code, newPassword: newPassword) } } label: {
                Text("Reset and sign in").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(code.count < 6 || newPassword.count < 8)
            Button("Back to sign in") { app.account.cancelPasswordReset() }
                .font(.caption)
        }
    }
}

private extension View {
    /// Usernames and addresses are typed as is: no capitals or corrections.
    func usernameInput() -> some View {
        #if os(iOS)
        textInputAutocapitalization(.never).autocorrectionDisabled()
        #else
        autocorrectionDisabled()
        #endif
    }
}

#Preview("Username fields") {
    UsernameSignInFields().padding().environment(AppSession.mock(signedIn: false))
}

#Preview("Password reset") {
    PasswordResetEntry().padding().environment(AppSession.mock(signedIn: false))
}
