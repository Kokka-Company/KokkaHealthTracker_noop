#if os(iOS)
import SwiftUI
import StrandDesign
import WhoopStore

/// Settings for the Experimental, default-off one-way export of daily metrics to the user's own
/// Kokka Health dashboard (self-hosted push protocol 1.0). The status line shows only a safe category
/// and the last success time — never response bodies, URLs or the token.
struct KokkaDashboardSyncView: View {
    @AppStorage(SelfHostedPushSettings.enabledKey) private var enabled = false
    @AppStorage(SelfHostedPushSettings.endpointKey) private var savedEndpoint = ""
    @AppStorage(SelfHostedPushSettings.accountEmailKey) private var savedAccountEmail = ""
    @ObservedObject private var service = SelfHostedPushService.shared

    @State private var endpointDraft = ""
    @State private var tokenDraft = ""
    @State private var accountEmailDraft = ""
    @State private var hasToken = SelfHostedPushTokenStore.hasToken
    @State private var formMessage: String?
    @State private var testResult: String?
    @State private var testing = false

    var body: some View {
        ScreenScaffold(title: "Kokka Dashboard sync",
                       subtitle: "Send daily metrics one way to a dashboard you own.") {
            configCard
            actionsCard
        }
        .onAppear {
            endpointDraft = savedEndpoint
            accountEmailDraft = savedAccountEmail
        }
    }

    private var configCard: some View {
        StrandCard(padding: 20) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    Image(systemName: "arrow.up.forward.app.fill")
                        .foregroundStyle(StrandPalette.accent)
                        .accessibilityHidden(true)
                    Text("Destination")
                        .font(StrandFont.headline)
                        .foregroundStyle(StrandPalette.textPrimary)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Endpoint URL").strandOverline()
                    TextField("https://your-dashboard/api/noop/push", text: $endpointDraft)
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .modifier(InsetField())
                        .accessibilityLabel("Endpoint URL")
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Token").strandOverline()
                    SecureField(hasToken ? "Saved — paste to replace" : "Paste your dashboard token", text: $tokenDraft)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .modifier(InsetField())
                        .accessibilityLabel("Token")
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Account email (optional)").strandOverline()
                    TextField("you@example.com", text: $accountEmailDraft)
                        .keyboardType(.emailAddress)
                        .textContentType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .modifier(InsetField())
                        .accessibilityLabel("Account email")
                    Text("Shown on the Today board so you can see which dashboard account this phone is linked to. Stored on this device only and never sent.")
                        .font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 10) {
                    NoopButton("Save", systemImage: "checkmark", kind: .primary, action: save)
                    if hasToken {
                        NoopButton("Remove token", systemImage: "trash", kind: .tertiary, action: removeToken)
                    }
                    Spacer()
                }
                if let formMessage {
                    Text(formMessage)
                        .font(StrandFont.caption)
                        .foregroundStyle(StrandPalette.textSecondary)
                }
                Toggle(isOn: $enabled) {
                    Text("Export daily metrics")
                        .font(StrandFont.subhead)
                        .foregroundStyle(StrandPalette.textPrimary)
                }
                .toggleStyle(.switch)
                .tint(StrandPalette.accent)
                .onChange(of: enabled) { _, on in
                    if on { service.trigger(.manual) }
                }
                Text("When on, NOOP sends the last 14 days of daily metrics (sleep, recovery, strain, HRV, resting HR, vitals, steps) to this endpoint after each strap sync and when the app opens. Only changed days are re-sent. Nothing is read back. Use HTTPS; plain HTTP is allowed only to a private-network IP address.")
                    .font(StrandFont.caption)
                    .foregroundStyle(StrandPalette.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var actionsCard: some View {
        StrandCard(padding: 20) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 10) {
                    NoopButton("Test connection", systemImage: "antenna.radiowaves.left.and.right",
                               kind: .secondary, action: test)
                        .disabled(testing)
                    NoopButton("Export now", systemImage: "arrow.up.circle", kind: .primary) {
                        service.trigger(.manual)
                    }
                    .disabled(!enabled || service.isRunning || !hasToken || savedEndpoint.isEmpty)
                    Spacer()
                }
                if testing {
                    Text("Testing…").font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                } else if let testResult {
                    Text("Test: \(testResult)").font(StrandFont.caption).foregroundStyle(StrandPalette.textSecondary)
                }
                Text(statusLine)
                    .font(StrandFont.caption)
                    .foregroundStyle(StrandPalette.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private var statusLine: String {
        let state = service.isRunning ? "Exporting…" : (service.lastStatus.isEmpty ? "Not run yet" : "Last result: \(service.lastStatus)")
        guard let last = service.lastSuccessAt else { return "\(state) · No successful export yet" }
        return "\(state) · Last success \(last.formatted(date: .abbreviated, time: .shortened))"
    }

    private func validatedEndpoint() -> PushEndpointPolicy.Endpoint? {
        switch PushEndpointPolicy.validate(endpointDraft) {
        case .success(let endpoint):
            return endpoint
        case .failure(let problem):
            formMessage = Self.message(for: problem)
            return nil
        }
    }

    private func save() {
        // The email is display-only, so it saves even when the endpoint below is rejected.
        let email = accountEmailDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        savedAccountEmail = email
        accountEmailDraft = email
        guard let endpoint = validatedEndpoint() else { return }
        savedEndpoint = endpoint.normalized
        endpointDraft = endpoint.normalized
        let token = tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        if !token.isEmpty {
            guard SelfHostedPushTokenStore.save(token) else {
                formMessage = "Couldn't save the token to the Keychain."
                return
            }
            tokenDraft = ""
        }
        hasToken = SelfHostedPushTokenStore.hasToken
        formMessage = hasToken ? "Saved." : "Saved. Add a token to enable exports."
    }

    private func removeToken() {
        SelfHostedPushTokenStore.clear()
        hasToken = false
        enabled = false
        formMessage = "Token removed. Export turned off."
    }

    private func test() {
        guard let endpoint = validatedEndpoint() else { return }
        let draft = tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let token = draft.isEmpty ? SelfHostedPushTokenStore.load() : draft, !token.isEmpty else {
            formMessage = "Enter a token first."
            return
        }
        formMessage = nil
        testing = true
        Task {
            let result = await SelfHostedPushService.testConnection(endpoint: endpoint, token: token)
            testResult = result
            testing = false
        }
    }

    private static func message(for problem: PushEndpointPolicy.Problem) -> String {
        switch problem {
        case .malformedURL: return "That doesn't look like a URL."
        case .unsupportedScheme: return "The URL must start with https://."
        case .userInfoNotAllowed: return "Remove the user name or password from the URL."
        case .fragmentNotAllowed: return "Remove the # part from the URL."
        case .missingHost: return "The URL needs a host name."
        case .invalidPort: return "The port number is invalid."
        case .httpRequiresLocalAddress: return "Plain http:// is only allowed to a private-network IP address. Use https://."
        }
    }
}

/// The inset text-field treatment used by the Coach key field, built from design tokens.
private struct InsetField: ViewModifier {
    func body(content: Content) -> some View {
        content
            .textFieldStyle(.plain)
            .font(StrandFont.body)
            .foregroundStyle(StrandPalette.textPrimary)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(StrandPalette.surfaceInset, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(StrandPalette.hairline, lineWidth: 1))
    }
}
#endif
