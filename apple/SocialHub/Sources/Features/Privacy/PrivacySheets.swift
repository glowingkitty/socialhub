// "Export my data" and "Delete account" from the ••• settings menu (docs/specs/privacy.md), for
// guests and accounts: the export is built on this device and handed to the share sheet; the
// deletion explains what happens, offers the export first, re-authenticates accounts (authenticator
// app, an emailed code or a passkey through the OS passkey sheet) and then wipes this device.
//
// Web counterparts: frontend/src/lib/components/PrivacyDialogs.tsx, PrivacyDialogs.css
import SwiftUI
import SocialHubKit
// Web counterpart: frontend/src/lib/components/PrivacyDialogs.tsx (same `privacy.*` keys).
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

enum PrivacySheetKind: Equatable {
    case export(auto: Bool)
    /// `confirmed`: DELETE was typed on the page before (Settings → Account → Delete account).
    case delete(confirmed: Bool)
}

struct ExportSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let auto: Bool
    let close: () -> Void

    @State private var fraction: Double?
    @State private var label = ""
    @State private var error = ""
    @State private var saved: URL?

    private var busy: Bool { fraction != nil && saved == nil && error.isEmpty }
    private var online: Bool { model.guest.live?.hasServerIdentity == true }

    var body: some View {
        CompactSheet(label: L10n.Privacy.exportTitle, maxWidth: 520, onClose: { if !busy { close() } }) {
            Text(online ? L10n.Privacy.exportIntroServer : L10n.Privacy.exportIntroDevice)
                .font(.lexend(14.4)).foregroundStyle(theme.ink).lineSpacing(3)
            RichText(L10n.Privacy.exportContents)
                .font(.lexend(13.6)).foregroundStyle(theme.muted)
            if let fraction {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: fraction).tint(theme.accent)
                        .accessibilityLabel(L10n.Privacy.a11yExportProgress)
                        .accessibilityIdentifier("export-progress")
                    Text(saved.map { L10n.Privacy.exportSavedName(name: $0.lastPathComponent) } ?? label)
                        .font(.lexend(13.6)).foregroundStyle(theme.ink)
                        .accessibilityIdentifier("export-status")
                }
            }
            if !error.isEmpty {
                Text(error).font(.lexend(13.6, .semibold)).foregroundStyle(theme.accent)
                    .accessibilityIdentifier("export-error")
            }
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                ProfileButton(title: saved == nil ? L10n.Common.cancel : L10n.Common.done, kind: .outline, identifier: "export-close") { if !busy { close() } }
                    .opacity(busy ? 0.5 : 1)
                if saved == nil {
                    ProfileButton(title: busy ? L10n.Privacy.exporting : L10n.Privacy.export, kind: .primary, identifier: "export-start") { if !busy { run() } }
                        .opacity(busy ? 0.5 : 1)
                }
            }
            .padding(.top, 4)
        }
        .accessibilityIdentifier("export-sheet")
        .onAppear { if auto { run() } }
    }

    private func run() {
        error = ""
        saved = nil
        fraction = 0
        label = L10n.Privacy.progressDevice
        Task {
            do {
                let url = try await model.exportData { value, text in
                    fraction = value
                    label = text
                }
                saved = url
                fraction = 1
                PrivacyShare.present(url, removing: url.deletingLastPathComponent())
            } catch {
                self.error = PrivacyText.friendly(error)
                fraction = nil
            }
        }
    }
}

struct DeleteAccountSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    var confirmed = false
    let close: () -> Void
    let exportFirst: () -> Void

    enum Step { case explain, verify, working, done }
    @State private var options: DeleteOptions?
    @State private var step: Step = .explain
    @State private var method: DeleteOptions.Method = .email
    @State private var typed = ""
    @State private var code = ""
    @State private var verification = ""
    @State private var error = ""

    private var account: Bool { options?.account == true }

    var body: some View {
        CompactSheet(label: step == .done ? L10n.Privacy.accountDeleted : L10n.Privacy.deleteAccount, maxWidth: 520, onClose: { if step == .done { model.finishDeletion() } else if step != .working { close() } }) {
            switch step {
            case .done: doneView
            case .explain where confirmed, .working where confirmed && !account: startingView
            case .explain: explainView
            case .verify, .working: verifyView
            }
        }
        .accessibilityIdentifier("delete-account-sheet")
        .task {
            do {
                let next = try await model.deleteOptions()
                options = next
                if let first = next.methods.first(where: { $0 != .confirm }) { method = first }
                if confirmed { if next.account { step = .verify } else { finish(nil) } }
            } catch {
                self.error = PrivacyText.friendly(error)
            }
        }
    }

    /// Confirmed before: a guest's deletion runs at once, an account's check follows when its ways are known.
    @ViewBuilder private var startingView: some View {
        if error.isEmpty {
            Text(options == nil ? L10n.Common.loading : L10n.Privacy.deleting).font(.lexend(14.4)).foregroundStyle(theme.ink)
                .accessibilityIdentifier("delete-working")
        } else {
            errorText
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                ProfileButton(title: L10n.Common.cancel, kind: .outline, identifier: "delete-cancel", action: close)
                if options != nil {
                    ProfileButton(title: L10n.Common.retry, kind: .danger, identifier: "delete-retry") { finish(nil) }
                }
            }
        }
    }

    @ViewBuilder private var explainView: some View {
        Text(account ? L10n.Privacy.deleteAccountTitle : L10n.Privacy.deleteDataTitle).font(.lexend(20, .bold)).foregroundStyle(theme.ink)
            .accessibilityAddTraits(.isHeader)
        VStack(alignment: .leading, spacing: 6) {
            ForEach(PrivacyText.consequences(account: account, online: model.guest.live?.hasServerIdentity == true), id: \.self) { line in
                HStack(alignment: .top, spacing: 8) {
                    Text(verbatim: "•").foregroundStyle(theme.muted)
                    RichText(line).font(.lexend(14.4)).foregroundStyle(theme.ink).lineSpacing(2)
                }
            }
        }
        .accessibilityIdentifier("delete-consequences")
        ProfileButton(title: L10n.Privacy.exportFirst, kind: .outline, identifier: "delete-export-first", action: exportFirst)
        Text(L10n.Privacy.typeDeleteLabel).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
        TextField("", text: $typed)
            .font(.lexend(16)).textFieldStyle(.plain).autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(.characters)
            #endif
            .padding(.vertical, 11).padding(.horizontal, 12)
            .background(RoundedRectangle(cornerRadius: 12).fill(theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line, lineWidth: 1))
            .accessibilityLabel(L10n.Privacy.typeDeleteLabel)
            .accessibilityIdentifier("delete-confirm-field")
        errorText
        HStack(spacing: 10) {
            Spacer(minLength: 0)
            ProfileButton(title: L10n.Common.cancel, kind: .outline, identifier: "delete-cancel", action: close)
            ProfileButton(title: account ? L10n.Common.continue : L10n.Common.delete, kind: .danger, identifier: "delete-continue") { confirm() }
                .opacity(options == nil || typed.trimmingCharacters(in: .whitespaces).uppercased() != "DELETE" ? 0.6 : 1)
        }
        .padding(.top, 4)
    }

    @ViewBuilder private var verifyView: some View {
        Text(L10n.Privacy.deleteAccountTitle).font(.lexend(20, .bold)).foregroundStyle(theme.ink)
        Text(L10n.Privacy.confirmItsYou).font(.lexend(14.4)).foregroundStyle(theme.ink)
        HStack(spacing: 8) {
            ForEach((options?.methods ?? []).filter { $0 != .confirm }, id: \.self) { m in
                Button { method = m; code = ""; error = "" } label: {
                    Text(m == .passkey ? L10n.Privacy.methodPasskey : m == .authenticator ? L10n.Privacy.methodAuthenticator : L10n.Privacy.methodEmail)
                        .font(.lexend(13.6, .medium)).foregroundStyle(method == m ? theme.inverse : theme.ink)
                        .padding(.vertical, 9).padding(.horizontal, 14)
                        .background(Capsule().fill(method == m ? theme.accent : theme.surface))
                }
                .buttonStyle(.pressable)
                .accessibilityAddTraits(method == m ? .isSelected : [])
                .accessibilityIdentifier("delete-method-\(m.rawValue)")
            }
        }
        if method == .passkey {
            Text(L10n.Privacy.passkeyPromptDevice).font(.lexend(13.6)).foregroundStyle(theme.muted)
                .accessibilityIdentifier("delete-passkey-note")
        } else {
            codeEntry
        }
        errorText
        HStack(spacing: 10) {
            Spacer(minLength: 0)
            ProfileButton(title: L10n.Common.cancel, kind: .outline, identifier: "delete-cancel") { if step != .working { close() } }
            ProfileButton(title: step == .working ? L10n.Privacy.deleting : L10n.Privacy.deleteAccount, kind: .danger, identifier: "delete-final") { verify() }
                .opacity(step == .working || (method != .passkey && code.count != 6) ? 0.6 : 1)
        }
        .padding(.top, 4)
    }

    @ViewBuilder private var codeEntry: some View {
        if method == .email {
            ProfileButton(title: !verification.isEmpty ? L10n.Onboarding.sendNewCode : (options?.email).map { L10n.Privacy.sendCodeTo(email: $0) } ?? L10n.Privacy.sendCodeToYourEmail, kind: .outline, identifier: "delete-send-code") {
                Task {
                    do { verification = try await model.sendDeleteCode() } catch { self.error = PrivacyText.friendly(error) }
                }
            }
        }
        Text(method == .email ? L10n.Onboarding.emailCodeLabel : L10n.Privacy.authenticatorAppCode).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
        TextField("", text: Binding(get: { code }, set: { code = String($0.filter(\.isNumber).prefix(6)) }))
            .font(.lexend(16)).textFieldStyle(.plain)
            #if os(iOS)
            .keyboardType(.numberPad).textContentType(.oneTimeCode)
            #endif
            .padding(.vertical, 11).padding(.horizontal, 12)
            .background(RoundedRectangle(cornerRadius: 12).fill(theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line, lineWidth: 1))
            .accessibilityLabel(method == .email ? L10n.Onboarding.emailCodeLabel : L10n.Privacy.authenticatorAppCode)
            .accessibilityIdentifier("delete-code-field")
    }

    @ViewBuilder private var doneView: some View {
        Text(account ? L10n.Privacy.deletedAccountTitle : L10n.Privacy.deletedDataTitle).font(.lexend(20, .bold)).foregroundStyle(theme.ink)
            .accessibilityIdentifier("delete-done-title")
        Text(account ? L10n.Privacy.deletedAccountBody : L10n.Privacy.deletedDataBody)
            .font(.lexend(14.4)).foregroundStyle(theme.ink)
        HStack {
            Spacer()
            ProfileButton(title: L10n.Onboarding.startOver, kind: .primary, identifier: "delete-start-over") { model.finishDeletion() }
        }
    }

    @ViewBuilder private var errorText: some View {
        if !error.isEmpty {
            Text(error).font(.lexend(13.6, .semibold)).foregroundStyle(theme.accent)
                .accessibilityIdentifier("delete-error")
        }
    }

    private func confirm() {
        guard typed.trimmingCharacters(in: .whitespaces).uppercased() == "DELETE" else {
            error = L10n.Privacy.typeDeleteError
            return
        }
        guard options != nil else { return }
        error = ""
        if account { step = .verify } else { finish(nil) }
    }

    private func verify() {
        guard step != .working else { return }
        if method == .passkey {
            guard let options else { return }
            step = .working
            error = ""
            Task {
                do {
                    try await model.deleteAccount(passkey: options)
                    Haptics.success()
                    step = .done
                } catch {
                    self.error = PrivacyText.friendly(error)
                    step = .verify
                }
            }
            return
        }
        guard code.count == 6 else { return }
        if method == .email {
            guard !verification.isEmpty else { error = L10n.Privacy.sendCodeFirst; return }
            finish(.email(verificationId: verification, code: code))
        } else {
            finish(.authenticator(code: code))
        }
    }

    private func finish(_ reauth: DeleteReauth?) {
        step = .working
        error = ""
        Task {
            do {
                try await model.deleteAccount(reauth)
                Haptics.success()
                step = .done
            } catch {
                self.error = PrivacyText.friendly(error)
                step = account ? .verify : .explain
            }
        }
    }
}

enum PrivacyText {
    /// What a deletion does (web DeleteAccountDialog list).
    static func consequences(account: Bool, online: Bool) -> [String] {
        var lines: [String]
        if account {
            lines = [L10n.Privacy.consequenceAccount, L10n.Privacy.consequenceAccountContent, L10n.Privacy.consequenceAccountDevices]
        } else {
            lines = [L10n.Privacy.consequenceGuestDevice]
            if online { lines.append(L10n.Privacy.consequenceGuestServer) }
        }
        lines.append(L10n.Privacy.consequenceMessages)
        lines.append(L10n.Privacy.consequenceRetention)
        return lines
    }

    static func friendly(_ error: Error) -> String {
        let text = String(describing: error)
        if text.contains("export_rate_limited") || text.contains("429") { return L10n.Privacy.errorExportRateLimited }
        if text.contains("invalid_verification") { return L10n.Privacy.errorCodeWrong }
        if text.contains("invalid_authenticator_code") { return L10n.Privacy.errorAuthenticatorWrong }
        if text.contains("passkey_cancelled") { return L10n.Privacy.errorPasskeyCancelled }
        if text.contains("too_many_attempts") { return L10n.Privacy.errorTooManyAttempts }
        if text.contains("reauthentication_required") { return L10n.Privacy.errorConfirmFirst }
        return L10n.Privacy.errorDeleteFailed
    }
}

/// Hands the export file to the system (share sheet on iPhone and iPad, Finder on the Mac):
/// an allowed native difference (AGENTS.md "System pickers … share sheet").
///
/// `removing`: the temporary folder holding the file (private: an export, a backup key). On
/// iPhone and iPad it goes as soon as the share sheet closes; on the Mac the file stays for
/// Finder until the next launch or sign-out (`PrivateTemporaryFiles.sweep`).
enum PrivacyShare {
    @MainActor static func present(_ url: URL, removing folder: URL? = nil) {
        if ProcessInfo.processInfo.arguments.contains("-SHUITest") { return }
        #if os(iOS)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        guard var top = scene?.windows.first(where: { $0.isKeyWindow })?.rootViewController ?? scene?.windows.first?.rootViewController else { return }
        while let presented = top.presentedViewController { top = presented }
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        if let folder {
            sheet.completionWithItemsHandler = { _, _, _, _ in try? FileManager.default.removeItem(at: folder) }
        }
        if let popover = sheet.popoverPresentationController {
            popover.sourceView = top.view
            popover.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
            popover.permittedArrowDirections = []
        }
        top.present(sheet, animated: true)
        #elseif os(macOS)
        NSWorkspace.shared.activateFileViewerSelecting([url])
        #endif
    }
}
