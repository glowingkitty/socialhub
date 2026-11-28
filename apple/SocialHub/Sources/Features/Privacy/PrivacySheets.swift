// "Export my data" and "Delete account" from the ••• settings menu (docs/specs/privacy.md), for
// guests and accounts: the export is built on this device and handed to the share sheet; the
// deletion explains what happens, offers the export first, re-authenticates accounts (authenticator
// app, an emailed code or a passkey through the OS passkey sheet) and then wipes this device.
//
// Web counterparts: frontend/src/lib/components/PrivacyDialogs.tsx, PrivacyDialogs.css
import SwiftUI
import SocialHubKit
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

enum PrivacySheetKind: Equatable {
    case export(auto: Bool)
    case delete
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
        CompactSheet(label: "Export my data", maxWidth: 520, onClose: { if !busy { close() } }) {
            Text("Export my data").font(.lexend(20, .bold)).foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            Text("One ZIP file with \(online ? "everything on this device and everything our server holds for your account, decrypted on this device" : "everything SocialHub keeps on this device"): your profile, consent record, contacts and notes, where you met, chats, posts and their photos and videos, and settings.")
                .font(.lexend(14.4)).foregroundStyle(theme.ink).lineSpacing(3)
            Text("It contains export.json (machine-readable), the original media files and index.html to read it in any browser.")
                .font(.lexend(13.6)).foregroundStyle(theme.muted)
            if let fraction {
                VStack(alignment: .leading, spacing: 6) {
                    ProgressView(value: fraction).tint(theme.accent)
                        .accessibilityLabel("Export progress")
                        .accessibilityIdentifier("export-progress")
                    Text(saved.map { "Saved \($0.lastPathComponent)" } ?? label)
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
                ProfileButton(title: saved == nil ? "Cancel" : "Done", kind: .outline, identifier: "export-close") { if !busy { close() } }
                    .opacity(busy ? 0.5 : 1)
                if saved == nil {
                    ProfileButton(title: busy ? "Exporting…" : "Export", kind: .primary, identifier: "export-start") { if !busy { run() } }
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
        label = "Reading this device"
        Task {
            do {
                let url = try await model.exportData { value, text in
                    fraction = value
                    label = text
                }
                saved = url
                fraction = 1
                PrivacyShare.present(url)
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
        CompactSheet(label: step == .done ? "Account deleted" : "Delete account", maxWidth: 520, onClose: { if step == .done { model.finishDeletion() } else if step != .working { close() } }) {
            switch step {
            case .done: doneView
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
            } catch {
                self.error = PrivacyText.friendly(error)
            }
        }
    }

    @ViewBuilder private var explainView: some View {
        Text(account ? "Delete your account" : "Delete your data").font(.lexend(20, .bold)).foregroundStyle(theme.ink)
            .accessibilityAddTraits(.isHeader)
        VStack(alignment: .leading, spacing: 6) {
            ForEach(PrivacyText.consequences(account: account, online: model.guest.live?.hasServerIdentity == true), id: \.self) { line in
                HStack(alignment: .top, spacing: 8) {
                    Text("•").foregroundStyle(theme.muted)
                    Text(LegalText.inline(line)).font(.lexend(14.4)).foregroundStyle(theme.ink).lineSpacing(2)
                }
            }
        }
        .accessibilityIdentifier("delete-consequences")
        ProfileButton(title: "Export my data first", kind: .outline, identifier: "delete-export-first", action: exportFirst)
        Text("Type DELETE to confirm").font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
        TextField("", text: $typed)
            .font(.lexend(16)).textFieldStyle(.plain).autocorrectionDisabled()
            #if os(iOS)
            .textInputAutocapitalization(.characters)
            #endif
            .padding(.vertical, 11).padding(.horizontal, 12)
            .background(RoundedRectangle(cornerRadius: 12).fill(theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line, lineWidth: 1))
            .accessibilityLabel("Type DELETE to confirm")
            .accessibilityIdentifier("delete-confirm-field")
        errorText
        HStack(spacing: 10) {
            Spacer(minLength: 0)
            ProfileButton(title: "Cancel", kind: .outline, identifier: "delete-cancel", action: close)
            ProfileButton(title: account ? "Continue" : "Delete", kind: .danger, identifier: "delete-continue") { confirm() }
                .opacity(options == nil || typed.trimmingCharacters(in: .whitespaces).uppercased() != "DELETE" ? 0.6 : 1)
        }
        .padding(.top, 4)
    }

    @ViewBuilder private var verifyView: some View {
        Text("Delete your account").font(.lexend(20, .bold)).foregroundStyle(theme.ink)
        Text("Confirm it’s you.").font(.lexend(14.4)).foregroundStyle(theme.ink)
        HStack(spacing: 8) {
            ForEach((options?.methods ?? []).filter { $0 != .confirm }, id: \.self) { m in
                Button { method = m; code = ""; error = "" } label: {
                    Text(m == .passkey ? "Passkey" : m == .authenticator ? "Authenticator app" : "Code by email")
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
            Text("Your device asks for your passkey.").font(.lexend(13.6)).foregroundStyle(theme.muted)
                .accessibilityIdentifier("delete-passkey-note")
        } else {
            codeEntry
        }
        errorText
        HStack(spacing: 10) {
            Spacer(minLength: 0)
            ProfileButton(title: "Cancel", kind: .outline, identifier: "delete-cancel") { if step != .working { close() } }
            ProfileButton(title: step == .working ? "Deleting…" : "Delete account", kind: .danger, identifier: "delete-final") { verify() }
                .opacity(step == .working || (method != .passkey && code.count != 6) ? 0.6 : 1)
        }
        .padding(.top, 4)
    }

    @ViewBuilder private var codeEntry: some View {
        if method == .email {
            ProfileButton(title: verification.isEmpty ? "Send a code to \(options?.email ?? "your email")" : "Send a new code", kind: .outline, identifier: "delete-send-code") {
                Task {
                    do { verification = try await model.sendDeleteCode() } catch { self.error = PrivacyText.friendly(error) }
                }
            }
        }
        Text(method == .email ? "Code from the email" : "Code from your authenticator app").font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
        TextField("", text: Binding(get: { code }, set: { code = String($0.filter(\.isNumber).prefix(6)) }))
            .font(.lexend(16)).textFieldStyle(.plain)
            #if os(iOS)
            .keyboardType(.numberPad).textContentType(.oneTimeCode)
            #endif
            .padding(.vertical, 11).padding(.horizontal, 12)
            .background(RoundedRectangle(cornerRadius: 12).fill(theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line, lineWidth: 1))
            .accessibilityLabel(method == .email ? "Code from the email" : "Code from your authenticator app")
            .accessibilityIdentifier("delete-code-field")
    }

    @ViewBuilder private var doneView: some View {
        Text(account ? "Your account was deleted" : "Your data was deleted").font(.lexend(20, .bold)).foregroundStyle(theme.ink)
            .accessibilityIdentifier("delete-done-title")
        Text(account ? "Everything our server held for your account is gone, and this device is cleared. We sent a confirmation to your email address."
             : "Everything SocialHub kept on this device is gone.")
            .font(.lexend(14.4)).foregroundStyle(theme.ink)
        HStack {
            Spacer()
            ProfileButton(title: "Start over", kind: .primary, identifier: "delete-start-over") { model.finishDeletion() }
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
            error = "Type DELETE to confirm."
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
            guard !verification.isEmpty else { error = "Send the code first."; return }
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
            lines = ["Your account, email address, username, passkeys and sign-ins are deleted from our server.",
                     "So are your profile and profile pictures, contacts, connections, posts with their photos and videos, likes, follows, events, places, and messages still waiting to be delivered.",
                     "All your devices are signed out and cleared the next time they connect."]
        } else {
            lines = ["Your profile, contacts and notes, chats, posts, photos and settings are deleted from this device, together with its keys."]
            if online { lines.append("Your device registration, connections, connection codes and requests are deleted from our server.") }
        }
        lines.append("**Messages you already sent stay on the devices of the people who received them.** Connected people see “deleted account”.")
        lines.append("We keep only what the law or abuse prevention requires (see the Privacy Policy). This cannot be undone.")
        return lines
    }

    static func friendly(_ error: Error) -> String {
        let text = String(describing: error)
        if text.contains("export_rate_limited") || text.contains("429") { return "You exported your data a moment ago. Please try again in a few minutes." }
        if text.contains("invalid_verification") { return "That code is wrong or expired. Request a new one." }
        if text.contains("invalid_authenticator_code") { return "That authenticator code is wrong. Try the next one." }
        if text.contains("passkey_cancelled") { return "Passkey check cancelled." }
        if text.contains("too_many_attempts") { return "Too many attempts. Please wait and try again." }
        if text.contains("reauthentication_required") { return "Confirm it’s you first." }
        return "Something went wrong. Nothing was deleted. Please try again."
    }
}

/// Hands the export file to the system (share sheet on iPhone and iPad, Finder on the Mac):
/// an allowed native difference (AGENTS.md "System pickers … share sheet").
enum PrivacyShare {
    @MainActor static func present(_ url: URL) {
        if ProcessInfo.processInfo.arguments.contains("-SHUITest") { return }
        #if os(iOS)
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first(where: { $0.activationState == .foregroundActive }) ?? scenes.first
        guard var top = scene?.windows.first(where: { $0.isKeyWindow })?.rootViewController ?? scene?.windows.first?.rootViewController else { return }
        while let presented = top.presentedViewController { top = presented }
        let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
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
