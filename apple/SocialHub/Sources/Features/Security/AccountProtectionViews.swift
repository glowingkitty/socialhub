// Account protection (docs/specs/login.md): the status at the top of Settings → Security, the
// "Login on a new device" choice (email code, authenticator app, password only), the
// authenticator setup with its QR code, the "turn off" warning, saving a new recovery key
// (Passwords, PDF, copy, then "type the last 4 characters"), and the one friendly "Protect your
// account" card and dialog (passkey first), also asked before signing out of an unprotected
// account. Copy: SocialHubKit `ProtectionCopy`, `ProtectAccountPolicy` (same strings as the web).
// Native differences (allowed): Save to Passwords uses the iCloud Keychain shared web credential
// (iOS/iPadOS; hidden on the Mac), Download PDF opens the system file exporter, haptics.
//
// Web counterparts: frontend/src/lib/components/AccountProtection.tsx, AccountProtection.css,
// frontend/src/lib/protect-account.ts, frontend/src/lib/recovery-key-pdf.ts,
// frontend/src/lib/components/NotificationAskCard.css (the card)
import SwiftUI
import SocialHubKit
import UniformTypeIdentifiers
#if os(iOS)
import Security
#endif

private let dangerColor = Color.hex(0xc0392b)
private let partlyColor = Color.hex(0xb7791f)

/// A shield with a tick (protected) or an exclamation mark.
struct ShieldGlyph: View {
    var good = true
    var body: some View {
        StrokeGlyph(path: "M12 3 5 6v5c0 4.5 3 8.3 7 10 4-1.7 7-5.5 7-10V6z" + (good ? "M9 12l2 2 4-4" : "M12 8v5M12 16.5v.01"), // i18n-ignore
                    size: 22, lineWidth: 1.8)
    }
}

// MARK: Status

/// The status at the top of Settings → Security (`.protection-summary`).
struct ProtectionSummaryView: View {
    @Environment(\.theme) private var theme
    let protection: AccountProtection

    private var level: AccountProtection.Level { protection.level }
    private var tint: Color { level == .good ? theme.accent : level == .partly ? partlyColor : dangerColor }
    private var headline: String {
        switch level {
        case .good: ProtectionCopy.protected
        case .risk: ProtectionCopy.atRisk
        case .partly: ProtectionCopy.partly
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ShieldGlyph(good: level == .good)
                .foregroundStyle(tint)
                .frame(width: 36, height: 36)
                .background(Circle().fill(tint.opacity(0.14)))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(headline).font(.lexend(14.4, .semibold)).foregroundStyle(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("protection-headline")
                ProtectionFacts(items: [ProtectionCopy.passkeys(protection.passkeys),
                                        protection.recoveryKey ? ProtectionCopy.recoveryOn : ProtectionCopy.recoveryOff,
                                        ProtectionCopy.factorLine(protection.secondFactor)])
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 12).padding(.horizontal, 14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("protection-summary-\(level.rawValue)")
    }
}

/// The facts under the headline, wrapping like the web's flex row.
private struct ProtectionFacts: View {
    @Environment(\.theme) private var theme
    let items: [String]
    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) { facts }
            VStack(alignment: .leading, spacing: 4) { facts }
        }
    }
    private var facts: some View {
        ForEach(items, id: \.self) { item in
            Text(item).font(.lexend(12.5)).foregroundStyle(theme.muted)
                .accessibilityIdentifier("protection-fact")
        }
    }
}

// MARK: Second step

/// "Login on a new device" (`SecondFactorChoice`): a radio group; changing it may ask "Confirm it’s
/// you" (the re-auth sheet runs the change again).
struct SecondFactorChoiceView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let protection: AccountProtection?
    @Binding var error: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(ProtectionCopy.factorTitle)
                .font(.lexend(15.2, .bold)).foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, 18)
            Text(ProtectionCopy.factorNote)
                .font(.lexend(12.8)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 6) {
                ForEach(SecondFactor.allCases, id: \.self) { method in option(method) }
            }
            .padding(.top, 4)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("security-second-factor")
    }

    private func option(_ method: SecondFactor) -> some View {
        let checked = protection?.secondFactor == method
        return Button { choose(method) } label: {
            HStack(alignment: .top, spacing: 10) {
                Circle()
                    .strokeBorder(checked ? theme.accent : theme.muted, lineWidth: 1.5)
                    .overlay { if checked { Circle().fill(theme.accent).padding(4) } }
                    .frame(width: 18, height: 18)
                    .padding(.top, 2)
                VStack(alignment: .leading, spacing: 2) {
                    Text(ProtectionCopy.factorLabel(method)).font(.lexend(14.4, .semibold)).foregroundStyle(theme.ink)
                    Text(ProtectionCopy.factorOptionNote(method)).font(.lexend(12.5))
                        .foregroundStyle(method == .off ? dangerColor : theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.vertical, 8).padding(.horizontal, 10)
            .frame(minHeight: 48)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(checked ? theme.accent.opacity(0.07) : .clear))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(checked ? theme.accent : theme.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .disabled(protection == nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(ProtectionCopy.factorLabel(method)), \(ProtectionCopy.factorOptionNote(method))") // i18n-ignore: two translated strings, read as label and note
        .accessibilityAddTraits(checked ? [.isButton, .isSelected] : .isButton)
        .accessibilityValue(checked ? L10n.Privacy.a11ySelected : "")
        .accessibilityIdentifier("second-factor-\(method.rawValue)")
    }

    private func choose(_ method: SecondFactor) {
        guard let protection, method != protection.secondFactor else { return }
        Haptics.tap()
        switch method {
        case .off: model.securitySheet = .secondFactorOff
        case .authenticator where !protection.authenticatorEnrolled: model.securitySheet = .authenticatorSetup
        default:
            Task { if let message = await model.runSecurity(.setSecondFactor(method, password: nil)) { error = message } }
        }
    }
}

/// "Turn off the second step?" with the warning and the password (`TurnOffDialog`).
struct TurnOffSecondFactorSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let close: () -> Void
    @State private var password = ""
    @State private var working = false
    @State private var error = ""

    var body: some View {
        CompactSheet(label: ProtectionCopy.offTitle, maxWidth: 480, onClose: { if !working { close() } }) {
            Text(ProtectionCopy.offTitle).font(.lexend(20, .bold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
            Text(ProtectionCopy.offWarning)
                .font(.lexend(14.4, .semibold)).foregroundStyle(dangerColor).lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.vertical, 10).padding(.horizontal, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(dangerColor.opacity(0.10)))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(dangerColor.opacity(0.35), lineWidth: 1))
                .accessibilityIdentifier("second-factor-off-warning")
            SecurityField(title: ProtectionCopy.offPassword, text: $password, secure: true, identifier: "second-factor-off-password",
                          currentPassword: true)
            if !error.isEmpty {
                Text(error).font(.lexend(13.6, .semibold)).foregroundStyle(theme.accent)
                    .accessibilityIdentifier("security-sheet-error")
            }
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                ProfileButton(title: L10n.Common.cancel, kind: .outline, identifier: "second-factor-off-cancel") { if !working { close() } }
                ProfileButton(title: ProtectionCopy.offConfirm, kind: .danger, identifier: "second-factor-off-confirm") { confirm() }
                    .disabled(password.isEmpty || working)
                    .opacity(password.isEmpty || working ? 0.6 : 1)
            }
            .padding(.top, 4)
        }
        .accessibilityIdentifier("second-factor-off-sheet")
    }

    private func confirm() {
        guard !password.isEmpty, !working else { return }
        working = true
        error = ""
        Task {
            // Done, or "Confirm it’s you" replaced this sheet and runs the change after it.
            if let message = await model.runSecurity(.setSecondFactor(.off, password: password)) { error = message }
            working = false
        }
    }
}

/// "Set up an authenticator app": QR code, setup key, the 6-digit code (`AuthenticatorSetupDialog`).
struct AuthenticatorSetupSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let close: () -> Void
    @State private var secret: String?
    @State private var qr: CGImage?
    @State private var code = ""
    @State private var working = false
    @State private var error = ""

    var body: some View {
        CompactSheet(label: ProtectionCopy.authTitle, maxWidth: 480, onClose: { if !working { close() } }) {
            Text(ProtectionCopy.authTitle).font(.lexend(20, .bold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
            Text(ProtectionCopy.authNote).font(.lexend(14.4)).foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            if let secret {
                if let qr {
                    Image(decorative: qr, scale: 1)
                        .interpolation(.none).resizable().scaledToFit()
                        .frame(width: 192, height: 192)
                        .padding(6).background(.white, in: RoundedRectangle(cornerRadius: 12))
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel(ProtectionCopy.authQRLabel)
                        .accessibilityIdentifier("authenticator-qr")
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(ProtectionCopy.authKey).font(.lexend(12.8)).foregroundStyle(theme.muted)
                    Text(ProtectionCopy.groupedKey(secret))
                        .font(.system(size: 15, weight: .medium, design: .monospaced)).foregroundStyle(theme.ink)
                        .textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityLabel(ProtectionCopy.authKey)
                        .accessibilityValue(ProtectionCopy.groupedKey(secret))
                        .accessibilityIdentifier("authenticator-key")
                }
            } else if error.isEmpty {
                Text(ProtectionCopy.preparing).font(.lexend(13.6)).foregroundStyle(theme.muted)
            }
            SecurityField(title: ProtectionCopy.authCode,
                          text: Binding(get: { code }, set: { code = String($0.filter(\.isNumber).prefix(6)) }),
                          secure: false, numeric: true, identifier: "authenticator-code")
            if !error.isEmpty {
                Text(error).font(.lexend(13.6, .semibold)).foregroundStyle(theme.accent)
                    .accessibilityIdentifier("security-sheet-error")
            }
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                ProfileButton(title: L10n.Common.cancel, kind: .outline, identifier: "authenticator-cancel") { if !working { close() } }
                ProfileButton(title: ProtectionCopy.authConfirm, kind: .primary, identifier: "authenticator-confirm") { confirm() }
                    .disabled(!ready)
                    .opacity(ready ? 1 : 0.6)
            }
            .padding(.top, 4)
        }
        .accessibilityIdentifier("authenticator-setup-sheet")
        .task {
            do {
                let setup = try await model.startAuthenticator()
                qr = ProfileQRCode.image(for: setup.uri)
                secret = setup.secret
            } catch {
                self.error = ProtectionCopy.errorText(error)
            }
        }
    }

    private var ready: Bool { !working && secret != nil && code.count == 6 }

    private func confirm() {
        guard ready else { return }
        working = true
        error = ""
        Task {
            do {
                try await model.confirmAuthenticator(code)
                Haptics.success()
                // Enrolled: now make it the second step (may ask "Confirm it’s you" first).
                if let message = await model.runSecurity(.setSecondFactor(.authenticator, password: nil)) {
                    model.securitySheet = nil
                    model.notify(message)
                }
            } catch {
                self.error = ProtectionCopy.errorText(error)
            }
            working = false
        }
    }
}

// MARK: Recovery key

/// The PDF for the system file exporter ("Download PDF").
struct RecoveryKeyPDFFile: FileDocument {
    static var readableContentTypes: [UTType] { [.pdf] }
    var data: Data
    init(key: String, email: String) { data = RecoveryKeyPDF.data(key: key, email: email) }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}

/// A new recovery key: save it, then type its last 4 characters to finish (`RecoveryKeySave`).
struct RecoveryKeySaveView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let key: String
    let email: String
    let onDone: () -> Void
    @State private var typed = ""
    @State private var exporting = false
    @State private var pdf: RecoveryKeyPDFFile?

    private var ok: Bool { RecoveryKeyPDF.confirms(typed, key: key) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(key)
                .font(.system(size: 16, weight: .semibold, design: .monospaced))
                .foregroundStyle(theme.ink)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12).fill(theme.surface))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line, lineWidth: 1))
                .accessibilityLabel(L10n.Onboarding.recoveryKey)
                .accessibilityValue(key)
                .accessibilityIdentifier("security-recovery-key")
            Text(ProtectionCopy.savedNote).font(.lexend(13.6)).foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { actions }
                VStack(alignment: .leading, spacing: 8) { actions }
            }
            SecurityField(title: ProtectionCopy.confirmLabel,
                          text: Binding(get: { typed }, set: { typed = String($0.uppercased().prefix(4)) }),
                          secure: false, identifier: "recovery-confirm-last4", characters: true)
            Text(ProtectionCopy.confirmNote).font(.lexend(12)).foregroundStyle(theme.muted)
            HStack {
                Spacer(minLength: 0)
                ProfileButton(title: ProtectionCopy.confirmDone, kind: .primary, identifier: "security-recovery-done") {
                    guard ok else { return }
                    Haptics.success()
                    onDone()
                }
                .disabled(!ok)
                .opacity(ok ? 1 : 0.6)
            }
            .padding(.top, 4)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("recovery-key-save")
        .fileExporter(isPresented: $exporting, document: pdf, contentType: .pdf,
                      defaultFilename: ProtectionCopy.pdfFilename) { _ in pdf = nil }
    }

    @ViewBuilder private var actions: some View {
        #if os(iOS)
        if Self.webCredentialDomain != nil {
            ProfileButton(title: ProtectionCopy.saveToPasswords, kind: .outline, identifier: "recovery-save-passwords") { saveToPasswords() }
        }
        #endif
        ProfileButton(title: ProtectionCopy.downloadPdf, kind: .outline, identifier: "recovery-download-pdf") {
            pdf = RecoveryKeyPDFFile(key: key, email: email)
            exporting = true
        }
        ProfileButton(title: ProtectionCopy.copy, kind: .outline, identifier: "security-recovery-copy") {
            if Pasteboard.copy(key) { model.notify(ProtectionCopy.copied) }
        }
    }

    /// The app's `webcredentials:` domain (apple/project.yml), where the web app's passwords live.
    static var webCredentialDomain: String? { URL(string: ShareLinks.liveOrigin)?.host }

    #if os(iOS)
    /// A separate iCloud Keychain entry, so the account password stays as it is (web
    /// `PasswordCredential` with id "<email> (recovery key)").
    private func saveToPasswords() {
        guard let domain = Self.webCredentialDomain else { return }
        let account = ProtectionCopy.passwordsAccount(email)
        let model = model
        SecAddSharedWebCredential(domain as CFString, account as CFString, key as CFString) { failure in
            let failed = failure != nil
            Task { @MainActor in
                if failed { model.notify(ProtectionCopy.passwordsFailed) } else { Haptics.success() }
            }
        }
    }
    #endif
}

// MARK: Protect your account

/// The floating card (like the notification ask), `ProtectAccountCard`.
struct ProtectAccountCard: View {
    @Environment(\.theme) private var theme
    let primary: () -> Void
    let notNow: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                ShieldGlyph()
                    .foregroundStyle(theme.accent)
                    .frame(width: 40, height: 40)
                    .background(Circle().fill(theme.accentSoft))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(ProtectAccountPolicy.title)
                        .font(.lexend(16, .bold)).foregroundStyle(theme.ink)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("protect-card-title")
                    Text(ProtectAccountPolicy.body)
                        .font(.lexend(13.6)).foregroundStyle(theme.muted)
                }
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            HStack(spacing: 8) {
                Spacer(minLength: 0)
                Button(action: notNow) {
                    Text(ProtectAccountPolicy.notNow)
                        .font(.lexend(14, .semibold)).foregroundStyle(theme.ink)
                        .padding(.horizontal, 18).frame(minHeight: 44)
                        .background(Capsule().fill(theme.surface))
                        .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
                        .contentShape(Capsule())
                }
                .buttonStyle(.pressableFlat)
                .accessibilityIdentifier("protect-card-not-now")
                Button(action: primary) {
                    Text(ProtectAccountPolicy.primary)
                        .font(.lexend(14, .bold)).foregroundStyle(theme.inverse)
                        .padding(.horizontal, 18).frame(minHeight: 44)
                        .background(Capsule().fill(theme.accent))
                        .contentShape(Capsule())
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("protect-card-primary")
            }
        }
        .padding(16)
        .frame(maxWidth: 420)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
        .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
        .padding(.horizontal, 12)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(ProtectAccountPolicy.title)
        .accessibilityIdentifier("protect-card")
    }
}

/// The shell's layer (`ProtectAccountHost`): checks on start, after security changes and every
/// 10 minutes; hidden while the notification card is up.
struct ProtectAccountLayer: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced

    var body: some View {
        ZStack(alignment: .top) {
            if model.protectAsk != nil, NotificationAskFlow.shared.shown == nil, model.securitySheet == nil {
                ProtectAccountCard(primary: { animate(reduced, Motion.small(reduced:)) { model.securitySheet = .protectAccount(signOut: false) } },
                                   notNow: { animate(reduced, Motion.small(reduced:)) { model.dismissProtectCard() } })
                    .transition(reduced ? .opacity : .move(edge: .top).combined(with: .opacity))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(Motion.small(reduced: reduced), value: model.protectAsk)
        .task(id: "\(model.guest.live?.isSignedIn == true)-\(model.securityRevision)") {
            while !Task.isCancelled {
                await model.refreshProtectAsk()
                try? await Task.sleep(for: .seconds(600))
            }
        }
    }
}

/// "Protect your account" / "Before you sign out" (`ProtectAccountDialog`): passkey first on Apple.
struct ProtectAccountSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let signOut: Bool
    let close: () -> Void
    @State private var working = false
    @State private var error = ""

    private var title: String { signOut ? ProtectAccountPolicy.signOutTitle : ProtectAccountPolicy.dialogTitle }

    var body: some View {
        CompactSheet(label: title, maxWidth: 480, onClose: { if !working { dismiss() } }) {
            Text(title).font(.lexend(20, .bold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
            Text(signOut ? ProtectAccountPolicy.signOutBody : ProtectAccountPolicy.body)
                .font(.lexend(14.4)).foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 8) {
                option(ProtectAccountPolicy.passkeyTitle, ProtectAccountPolicy.passkeyNote, first: true,
                       identifier: "protect-option-passkey") { run(.protectWithPasskey) }
                option(ProtectAccountPolicy.recoveryTitle, ProtectAccountPolicy.recoveryNote, first: false,
                       identifier: "protect-option-recovery") { run(.protectWithRecoveryKey) }
            }
            if !error.isEmpty {
                Text(error).font(.lexend(13.6, .semibold)).foregroundStyle(theme.accent)
                    .accessibilityIdentifier("security-sheet-error")
            }
            HStack {
                Spacer(minLength: 0)
                if signOut {
                    ProfileButton(title: ProtectAccountPolicy.signOutAnyway, kind: .outline, identifier: "protect-sign-out-anyway") {
                        close()
                        model.signOutLive()
                    }
                } else {
                    ProfileButton(title: ProtectAccountPolicy.notNow, kind: .outline, identifier: "protect-not-now") { dismiss() }
                }
            }
            .padding(.top, 4)
        }
        .accessibilityIdentifier(signOut ? "protect-sign-out-sheet" : "protect-account-sheet")
    }

    private func option(_ title: String, _ note: String, first: Bool, identifier: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title).font(.lexend(15.2, .semibold)).foregroundStyle(theme.ink)
                Text(note).font(.lexend(12.8)).foregroundStyle(theme.muted).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.vertical, 12).padding(.horizontal, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(first ? theme.accent : theme.line, lineWidth: 1))
            .shadow(color: theme.shadow.opacity(0.5), radius: 2, x: 0, y: 1)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressable)
        .disabled(working)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }

    /// Closing the card's dialog counts as "Not now" (web `close`); the sign-out ask just closes.
    private func dismiss() {
        if !signOut { model.dismissProtectCard() }
        close()
    }

    private func run(_ action: SecurityAction) {
        guard !working else { return }
        working = true
        error = ""
        Task {
            // Done (the next sheet or a toast), or "Confirm it’s you" took over and runs it after.
            if let message = await model.runSecurity(action) { error = message }
            working = false
        }
    }
}

/// The key made from the protect dialog: "Your recovery key" and the save flow.
struct ProtectRecoveryKeySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let key: String
    let close: () -> Void

    var body: some View {
        // Closing it counts as "Not now" for the card, like closing the web dialog.
        CompactSheet(label: ProtectionCopy.savedTitle, maxWidth: 480, onClose: { model.dismissProtectCard(); close() }) {
            Text(ProtectionCopy.savedTitle).font(.lexend(20, .bold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
            RecoveryKeySaveView(key: key, email: model.protectEmail.isEmpty ? (model.securityAccount?.status?.email ?? "") : model.protectEmail) {
                model.protectAsk = nil
                close()
                model.notify(ProtectAccountPolicy.done)
            }
        }
        .accessibilityIdentifier("protect-recovery-sheet")
    }
}
