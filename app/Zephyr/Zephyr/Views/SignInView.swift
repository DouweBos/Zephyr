// Views/SignInView.swift
// Zephyr
//
// Sign in with Apple, Google or an emailed code, through Clerk on clerk.houwert.dev.

import AuthenticationServices
import SwiftUI
import ZephyrKit

struct SignInView: View {
    @Environment(AppSession.self) private var app
    @Environment(\.dismiss) private var dismiss
    var embedded = false

    var body: some View {
        if embedded {
            SignInForm(onDone: {})
        } else {
            NavigationStack {
                SignInForm(onDone: { dismiss() })
                    .padding(Theme.Spacing.xl)
                    .frame(maxWidth: 440)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Theme.background)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Not now") { dismiss() } }
                    }
            }
            #if os(macOS)
            .frame(width: 460, height: 520)
            #endif
        }
    }
}

struct SignInForm: View {
    @Environment(AppSession.self) private var app
    let onDone: () -> Void
    @State private var email = ""
    @State private var code = ""

    private var account: AccountStore { app.account }

    var body: some View {
        VStack(spacing: Theme.Spacing.lg) {
            VStack(spacing: Theme.Spacing.sm) {
                Image(systemName: "person.crop.circle")
                    .font(.system(size: 44))
                    .foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
                Text(app.addingRider ? "Add a rider" : rejoining.map { "Sign in as \($0)" } ?? "Sign in to Zephyr").font(.pageTitle)
                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
                    .multilineTextAlignment(.center)
            }
            if account.isSignedIn && !app.addingRider {
                Label("Signed in as \(account.profile?.displayName ?? "you")", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Theme.success)
                Button("Done", action: onDone).buttonStyle(.borderedProminent)
            } else if account.awaitingEmailCode {
                codeEntry
            } else {
                providers
            }
            if let error = account.error {
                Text(error).font(.caption).foregroundStyle(Theme.danger).multilineTextAlignment(.center)
            }
        }
        .disabled(account.phase == .signingIn)
        .onChange(of: account.isSignedIn) { _, signedIn in
            if signedIn {
                Haptics.play(.success)
                app.perform(.syncNow)
                onDone()
            }
        }
    }

    /// A rider switched to whose session went signs in again as themselves.
    private var rejoining: String? {
        guard !account.isSignedIn, let rider = app.rider else { return nil }
        return rider.profile.displayName
    }

    private var subtitle: String {
        if app.addingRider {
            return "Each rider on this Mac signs in to their own account and gets their own plan, rides and settings."
        }
        if rejoining != nil { return "Your session on this Mac ended. Sign in again to carry on with your plan." }
        return "Your plan syncs between iPhone and Mac, and Strava, Garmin and Zwift connect through your account."
    }

    private var providers: some View {
        VStack(spacing: Theme.Spacing.md) {
            appleButton
            Button { Task { await account.signIn(with: .google) } } label: {
                Label("Continue with Google", systemImage: "globe").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            HStack {
                Rectangle().fill(Theme.border).frame(height: 1)
                Text("or").font(.caption).foregroundStyle(Theme.textSecondary)
                Rectangle().fill(Theme.border).frame(height: 1)
            }
            TextField("Email", text: $email)
                .textContentType(.emailAddress)
                #if os(iOS)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                #endif
                .textFieldStyle(.roundedBorder)
            Button { Task { await account.sendEmailCode(email) } } label: {
                Label("Email me a code", systemImage: "envelope").frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .disabled(!email.contains("@"))
        }
    }

    @ViewBuilder private var appleButton: some View {
        #if os(iOS)
        SignInWithAppleButton(.continue) { request in
            request.requestedScopes = [.fullName, .email]
        } onCompletion: { result in
            guard case .success(let authorization) = result,
                  let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let token = credential.identityToken.flatMap({ String(data: $0, encoding: .utf8) }) else { return }
            Task { await account.signIn(with: .apple, appleIDToken: token) }
        }
        .frame(height: 44)
        .accessibilityLabel("Continue with Apple")
        #else
        // The Mac build has no Sign in with Apple entitlement; Clerk runs Apple's web flow instead.
        Button { Task { await account.signIn(with: .apple) } } label: {
            Label("Continue with Apple", systemImage: "apple.logo").frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        #endif
    }

    private var codeEntry: some View {
        VStack(spacing: Theme.Spacing.md) {
            Text("Enter the code sent to \(email).").font(.subheadline)
            TextField("Code", text: $code)
                .textContentType(.oneTimeCode)
                .textFieldStyle(.roundedBorder)
                .font(.metricSmall)
            Button { Task { await account.verifyEmailCode(code) } } label: {
                Text("Verify").frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(code.count < 6)
            Button("Use another email") { account.cancelEmailCode() }
                .font(.caption)
        }
    }
}

#Preview("Sign in") {
    SignInView().environment(AppSession.mock(signedIn: false))
}
