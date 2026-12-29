// Views/Assistant/ClaudeLoginSheet.swift
// Zephyr
//
// "Add Claude Account": runs `claude auth login` for a fresh account of the rider's and shows its output, the
// sign-in link, and a field for the code the browser shows when the CLI can't catch the callback itself.

#if os(macOS)
import SwiftUI
import ZephyrKit

struct ClaudeLoginSheet: View {
    @Environment(AppSession.self) private var app
    @Environment(\.openURL) private var openURL
    let session: ClaudeLoginSession
    @State private var code = ""

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
            HStack(alignment: .top, spacing: Theme.Spacing.md) {
                Image(systemName: "sparkles").font(.title2).foregroundStyle(Theme.accent).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.cardTitle).foregroundStyle(Theme.textPrimary)
                    Text("Sign in with the Claude account Zephyr should use for you. Your Mac's own Claude login stays untouched.")
                        .font(.callout).foregroundStyle(Theme.textSecondary)
                }
            }
            status
            log
            if session.needsCode && session.isRunning { codeField }
            HStack {
                if let url = session.authURL, session.isRunning {
                    Button("Open Sign-In Page", systemImage: "safari") { openURL(url) }
                }
                Spacer()
                if case .succeeded = session.phase {
                    Button("Done") { app.assistant.dismissLogin() }.keyboardShortcut(.defaultAction)
                } else {
                    Button(session.isRunning ? "Cancel" : "Close") { app.assistant.dismissLogin() }.keyboardShortcut(.cancelAction)
                    if case .failed = session.phase {
                        Button("Try Again") { session.start() }.keyboardShortcut(.defaultAction)
                    }
                }
            }
        }
        .padding(Theme.Spacing.xl)
        .frame(width: 520)
        .background(Theme.background)
    }

    private var title: String { session.account.email.map { "Sign in again as \($0)" } ?? "Add Claude Account" }

    @ViewBuilder private var status: some View {
        switch session.phase {
        case .idle, .waiting:
            progress(session.authURL == nil ? "Starting the Claude CLI" : "Finish signing in in your browser")
        case .verifying:
            progress("Checking the account")
        case .succeeded(let account):
            Banner(symbol: "checkmark.circle.fill",
                   message: ["Signed in", account.email, account.planDescription].compactMap { $0 }.joined(separator: " · "), tone: .positive)
        case .failed(let message):
            Banner(symbol: "exclamationmark.triangle.fill", message: message, tone: .negative)
        case .cancelled:
            Banner(symbol: "xmark.circle", message: "Sign-in was cancelled.")
        }
    }

    private func progress(_ text: String) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
            ProgressView().controlSize(.small)
            Text(text).font(.callout).foregroundStyle(Theme.textSecondary)
        }
    }

    private var log: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(session.lines.enumerated()), id: \.offset) { index, line in Text(line).id(index) }
                    if session.lines.isEmpty { Text("Waiting for the CLI").foregroundStyle(Theme.textSecondary) }
                }
                .font(.caption.monospaced())
                .foregroundStyle(Theme.textSecondary)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(Theme.Spacing.md)
            }
            .frame(height: 140)
            .background(Theme.subtleFill, in: RoundedRectangle(cornerRadius: Theme.Radius.row))
            .onChange(of: session.lines.count) { proxy.scrollTo(session.lines.count - 1, anchor: .bottom) }
        }
    }

    private var codeField: some View {
        HStack(spacing: Theme.Spacing.sm) {
            TextField("Paste the code from the browser", text: $code)
                .textFieldStyle(.roundedBorder)
                .onSubmit(submit)
            Button("Submit", action: submit).disabled(code.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }

    private func submit() {
        session.submit(code: code)
        code = ""
    }
}

/// Presents the login sheet in the window (or sheet) that started it.
private struct ClaudeLoginPresenter: ViewModifier {
    @Environment(AppSession.self) private var app
    let origin: AssistantController.LoginOrigin

    func body(content: Content) -> some View {
        content.sheet(isPresented: Binding {
            app.assistant.login != nil && app.assistant.loginOrigin == origin
        } set: { shown in
            if !shown { app.assistant.dismissLogin() }
        }) {
            if let session = app.assistant.login { ClaudeLoginSheet(session: session).environment(app) }
        }
    }
}

extension View {
    func claudeLoginSheet(from origin: AssistantController.LoginOrigin) -> some View {
        modifier(ClaudeLoginPresenter(origin: origin))
    }
}
#endif

#if os(macOS)
#Preview("Claude sign-in") {
    let app = AppSession.preview()
    let cli = ClaudeCLI(url: URL(fileURLWithPath: "/usr/bin/false"), source: .development)
    ClaudeLoginSheet(session: ClaudeLoginSession(cli: cli, store: app.assistant.store, account: ClaudeAccount(), isNewAccount: true))
        .environment(app)
}
#endif
