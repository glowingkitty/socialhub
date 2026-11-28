// The private name (how you introduce yourself, end-to-end encrypted in the private profile):
// the labelled field used by signup step 1 ("Introduce yourself", with the private photo) and
// Edit profile, and the Edit profile form that shows the public username next to it (guests can
// rename both; an account's username is shown, not changed). Saving goes through the shared Rust
// core (`LiveSession.setPrivateName`); copy and rules are SocialHubKit `PrivateName`.
//
// Bare-preview states (UI tests): `-SHUITest -SHProfileNamesPreview <variant>` shows the form
// with the variants of the web's ProfileNamesForm.preview.ts.
//
// Web counterparts: frontend/src/lib/components/PrivateNameField.tsx, PrivateNameField.css,
// PrivateNameField.preview.ts, frontend/src/lib/components/ProfileNamesForm.tsx,
// ProfileNamesForm.preview.ts, frontend/src/lib/pages/ProfilePage.tsx (OwnNamesEditor)
import SwiftUI
import SocialHubKit

/// `.private-name-field`: label, 1rem input with 12pt corners, help or error line.
struct PrivateNameField: View {
    @Environment(\.theme) private var theme
    @Binding var text: String
    var error = ""
    var disabled = false
    var identifier = "private-name"
    var onSubmit: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(PrivateName.label).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
            TextField("", text: Binding(get: { text }, set: { text = String($0.prefix(PrivateName.maxLength)) }),
                      prompt: Text(PrivateName.placeholder).foregroundStyle(theme.muted))
                .font(.lexend(16))
                .foregroundStyle(theme.ink)
                .textFieldStyle(.plain)
                #if os(iOS)
                .textInputAutocapitalization(.words)
                .textContentType(.givenName)
                #endif
                .submitLabel(.continue)
                .onSubmit(onSubmit)
                .disabled(disabled)
                .padding(.vertical, 11).padding(.horizontal, 12)
                .background(RoundedRectangle(cornerRadius: 12).fill(theme.surface))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(error.isEmpty ? theme.line : theme.accent, lineWidth: 1))
                .opacity(disabled ? 0.6 : 1)
                .accessibilityLabel(PrivateName.label)
                .accessibilityValue(text)
                .accessibilityIdentifier(identifier)
            Text(error.isEmpty ? PrivateName.help : error)
                .font(.lexend(12.8, error.isEmpty ? .regular : .semibold))
                .foregroundStyle(error.isEmpty ? theme.muted : theme.accent)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("\(identifier)-help")
        }
    }
}

/// Edit profile: the username next to the private name; only changed values are saved
/// (web ProfileNamesForm).
struct ProfileNamesFormView: View {
    @Environment(\.theme) private var theme
    let username: String
    let usernameEditable: Bool
    let savedPrivateName: String
    /// Saves the change; a thrown error is shown under the form.
    let onSave: (PrivateName.Change) async throws -> Void
    var onCancel: (() -> Void)?

    @State private var name = ""
    @State private var personal = ""
    @State private var usernameError = ""
    @State private var nameError = ""
    @State private var saving = false
    @State private var saved = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if usernameEditable {
                LocalUsernameField(text: Binding(get: { name }, set: { name = $0; usernameError = ""; saved = false }),
                                   invalid: !usernameError.isEmpty, identifier: "profile-names-username", onSubmit: save)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text(PrivateName.usernameLabel).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
                    Text(username)
                        .font(.lexend(16))
                        .foregroundStyle(theme.ink)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 11).padding(.horizontal, 12)
                        .background(RoundedRectangle(cornerRadius: 12).fill(theme.surfaceSoft))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(theme.line, lineWidth: 1))
                        .accessibilityLabel(PrivateName.usernameLabel)
                        .accessibilityValue(username)
                        .accessibilityIdentifier("profile-names-username")
                }
            }
            Text(usernameEditable ? PrivateName.usernameHelpGuest : PrivateName.usernameHelpAccount)
                .font(.lexend(13.6))
                .foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            PrivateNameField(text: Binding(get: { personal }, set: { personal = $0; nameError = ""; saved = false }),
                             error: nameError, disabled: saving, identifier: "profile-names-private", onSubmit: save)
            if !usernameError.isEmpty {
                Text(usernameError)
                    .font(.lexend(13.6, .semibold))
                    .foregroundStyle(theme.accent)
                    .accessibilityIdentifier("profile-names-error")
            }
            if saved {
                Text(PrivateName.saved)
                    .font(.lexend(13.6))
                    .foregroundStyle(theme.muted)
                    .accessibilityIdentifier("profile-names-saved")
            }
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                if let onCancel {
                    ProfileButton(title: "Cancel", kind: .outline, identifier: "profile-names-cancel", action: onCancel)
                }
                ProfileButton(title: saving ? PrivateName.saving : "Save", kind: .primary, identifier: "profile-names-save", action: save)
                    .disabled(saving)
                    .opacity(saving ? 0.6 : 1)
            }
            .padding(.top, 4)
        }
        .onAppear { name = username; personal = savedPrivateName }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(PrivateName.formLabel)
        .accessibilityIdentifier("profile-names-form")
    }

    private func save() {
        guard !saving else { return }
        switch PrivateName.change(username: name, savedUsername: username, usernameEditable: usernameEditable,
                                  privateName: personal, savedPrivateName: savedPrivateName) {
        case .failure(let error):
            usernameError = error.username
            nameError = error.privateName
        case .success(let change):
            saving = true
            Task {
                do {
                    try await onSave(change)
                    saved = true
                } catch {
                    usernameError = CoreErrors.message(error)
                }
                saving = false
            }
        }
    }
}

/// Edit profile wired to the live session: loads the private name, then saves the change
/// (a guest rename first, then the private name) through the core.
struct LiveProfileNamesForm: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let live: LiveSession
    let usernameEditable: Bool
    var onDone: (() -> Void)?
    @State private var savedPrivateName: String?

    var body: some View {
        Group {
            if let savedPrivateName {
                ProfileNamesFormView(username: live.username, usernameEditable: usernameEditable,
                                     savedPrivateName: savedPrivateName, onSave: save, onCancel: onDone)
            } else {
                Text("Loading your profile…")
                    .font(.lexend(13.6))
                    .foregroundStyle(theme.muted)
                    .accessibilityIdentifier("profile-names-loading")
            }
        }
        .task { savedPrivateName = (try? await live.privateName()) ?? "" }
    }

    private func save(_ change: PrivateName.Change) async throws {
        if let username = change.username { try await live.rename(username) }
        if let name = change.privateName { savedPrivateName = try await live.setPrivateName(name) }
        if !change.isEmpty { model.notify(PrivateName.savedNotice) }
        onDone?()
    }
}

/// The variants of the web's ProfileNamesForm.preview.ts (UI tests; actions only show which ran).
enum ProfileNamesPreviews {
    struct Variant {
        let username: String
        let usernameEditable: Bool
        let privateName: String
        let failing: Bool
    }

    static func variant(_ name: String) -> Variant? {
        switch name {
        case "default": return Variant(username: "chris_k", usernameEditable: false, privateName: "Christopher", failing: false)
        case "noPrivateName": return Variant(username: "chris_k", usernameEditable: false, privateName: "", failing: false)
        case "guest": return Variant(username: "mika_42", usernameEditable: true, privateName: "Mika", failing: false)
        case "failing": return Variant(username: "chris_k", usernameEditable: false, privateName: "Christopher", failing: true)
        default: return nil
        }
    }

    /// `-SHProfileNamesPreview <variant>` (UI tests only).
    static let launch: String? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-SHUITest"), let index = arguments.firstIndex(of: "-SHProfileNamesPreview"),
              arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }()
}

/// The bare ProfileNamesForm preview page (centred, 24pt padding, at most 700pt wide).
struct ProfileNamesPreviewLayer: View {
    @Environment(\.theme) private var theme
    let variant: String
    @State private var action = ""

    var body: some View {
        ZStack {
            theme.page.ignoresSafeArea()
            ScrollView {
                if let preview = ProfileNamesPreviews.variant(variant) {
                    ProfileNamesFormView(username: preview.username, usernameEditable: preview.usernameEditable,
                                         savedPrivateName: preview.privateName,
                                         onSave: { change in
                                             if preview.failing { throw CoreError("transport_failed") }
                                             action = "save:\(change.username ?? "-"):\(change.privateName ?? "-")"
                                         },
                                         onCancel: { action = "cancel" })
                        .frame(maxWidth: 700)
                        .padding(24)
                        .frame(maxWidth: .infinity)
                }
            }
            Text(action)
                .font(.lexend(1))
                .opacity(0.01)
                .accessibilityIdentifier("preview-action")
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
        .accessibilityIdentifier("profile-names-preview")
    }
}
