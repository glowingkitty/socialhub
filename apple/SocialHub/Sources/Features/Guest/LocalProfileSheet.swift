// The compact name and consent sheet (opened by `GuestSession.require`; guests enter only their
// private name since 30 Nov 2026, no username), the guest's "Edit profile" sheet (the name), and
// the small sheet container both use: bottom-anchored on
// phones, centred from 700pt, over a dimmed backdrop that closes it.
//
// Web counterparts: frontend/src/lib/components/LocalProfileForm.tsx, LocalProfileSheet.tsx,
// LocalProfileSheet.css, frontend/src/lib/pages/ProfilePage.tsx (rename sheet)
// A live guest's Edit profile adds private interests: frontend/src/lib/components/InterestsEditor.tsx.
import SwiftUI
import SocialHubKit

/// `.local-profile-sheet`: 420pt card, 24pt corners, 20/18/16 padding.
struct CompactSheet<Content: View>: View {
    @Environment(\.theme) private var theme
    let label: String
    var maxWidth: CGFloat = 420
    var connection = false
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    let onClose: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        GeometryReader { proxy in
            let centred = !connection && proxy.size.width >= 700
            ZStack(alignment: centred ? .center : .bottom) {
                Color.black.opacity(0.4)
                    .background { if connection { Rectangle().fill(.ultraThinMaterial) } }
                    .ignoresSafeArea()
                    .onTapGesture(perform: onClose)
                    .accessibilityHidden(true)
                ScrollView {
                    VStack(alignment: .leading, spacing: 10, content: content)
                        .padding(.top, 20).padding(.horizontal, 18).padding(.bottom, 16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
                .fixedSize(horizontal: false, vertical: true)
                .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(theme.page))
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
                .frame(maxWidth: min(maxWidth, proxy.size.width - 24))
                .padding(.bottom, centred ? 0 : 12)
                .accessibilityElement(children: .contain)
                .accessibilityLabel(label)
                .accessibilityAddTraits(.isModal)
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .transition(connection && !reducedMotion ? .move(edge: .bottom).combined(with: .opacity) : .opacity)
    }
}

/// The labelled text field of the local profile forms (`.local-profile-field`).
struct LocalUsernameField: View {
    @Environment(\.theme) private var theme
    @Binding var text: String
    var invalid = false
    var identifier: String
    var onSubmit: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Username").font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
            TextField("", text: Binding(get: { text }, set: { text = LocalUsername.normalize($0) }))
                .font(.lexend(16))
                .foregroundStyle(theme.ink)
                .textFieldStyle(.plain)
                .autocorrectionDisabled()
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .textContentType(.username)
                #endif
                .submitLabel(.continue)
                .onSubmit(onSubmit)
                .padding(.vertical, 11).padding(.horizontal, 12)
                .background(RoundedRectangle(cornerRadius: 12).fill(theme.surface))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(invalid ? theme.accent : theme.line, lineWidth: 1))
                .accessibilityLabel("Username")
                .accessibilityValue(text)
                .accessibilityIdentifier(identifier)
        }
    }
}

/// The guest sheet's name field (web LocalProfileForm "Your name"): free text, no username rules.
struct LocalNameField: View {
    @Environment(\.theme) private var theme
    @Binding var text: String
    var invalid = false
    var identifier: String
    var onSubmit: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(PrivateName.sheetLabel).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
            TextField("", text: Binding(get: { text }, set: { text = String($0.prefix(PrivateName.maxLength)) }),
                      prompt: Text(PrivateName.sheetPlaceholder).foregroundStyle(theme.muted))
                .font(.lexend(16))
                .foregroundStyle(theme.ink)
                .textFieldStyle(.plain)
                #if os(iOS)
                .textInputAutocapitalization(.words)
                .textContentType(.givenName)
                #endif
                .submitLabel(.continue)
                .onSubmit(onSubmit)
                .padding(.vertical, 11).padding(.horizontal, 12)
                .background(RoundedRectangle(cornerRadius: 12).fill(theme.surface))
                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(invalid ? theme.accent : theme.line, lineWidth: 1))
                .accessibilityLabel(PrivateName.sheetLabel)
                .accessibilityValue(text)
                .accessibilityIdentifier(identifier)
        }
    }
}

struct LocalProfileSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let prompt: ProfilePrompt

    @State private var name = ""
    @State private var agreed = false
    @State private var touched = false

    private var problem: String { PrivateName.problem(name, required: true) }

    var body: some View {
        CompactSheet(label: prompt.renewal ? "Updated terms" : "Your profile", connection: prompt.reason == .connect, onClose: model.guest.dismissPrompt) {
            Text(prompt.renewal ? "Updated terms" : "Your profile")
                .font(.lexend(20, .bold))
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("local-profile-title")
            Text((prompt.renewal ? "Our Terms of Use or Privacy Policy changed. Please review and accept them to continue."
                  : prompt.reason.note) + (prompt.reason == .connect
                      ? " They’ll see your name when you connect."
                      : " It stays on this device until you create an account."))
                .font(.lexend(13.6))
                .foregroundStyle(theme.muted)
                .lineSpacing(3)
                .accessibilityIdentifier("local-profile-note")
            LocalNameField(text: $name, invalid: touched && !problem.isEmpty, identifier: "local-profile-name", onSubmit: submit)
            Text(touched && !problem.isEmpty ? problem : PrivateName.sheetHelp)
                .font(.lexend(13.6, touched && !problem.isEmpty ? .semibold : .regular))
                .foregroundStyle(touched && !problem.isEmpty ? theme.accent : theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("local-profile-name-help")
            consentRow
            if touched && !agreed {
                Text("Accept the Terms of Use and the Privacy Policy to continue.")
                    .font(.lexend(13.6, .semibold))
                    .foregroundStyle(theme.accent)
                    .accessibilityIdentifier("local-profile-consent-error")
            }
            // Web LocalProfileForm `.local-profile-more`.
            Text("See also the **[Community Guidelines](socialhub-legal://guidelines)** and the **[Imprint](socialhub-legal://imprint)**.")
                .font(.lexend(13.6))
                .foregroundStyle(theme.muted)
                .tint(theme.accent)
                .environment(\.openURL, OpenURLAction { url in
                    guard url.scheme == LegalLink.scheme, let doc = LegalDoc(rawValue: url.host ?? "") else { return .systemAction }
                    model.guest.legalDoc = doc
                    return .handled
                })
                .accessibilityIdentifier("local-profile-more-legal")
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                ProfileButton(title: "Not now", kind: .outline, identifier: "local-profile-cancel", action: model.guest.dismissPrompt)
                ProfileButton(title: "Continue", kind: .primary, identifier: "local-profile-continue", action: submit)
                    .opacity(!problem.isEmpty || !agreed ? 0.6 : 1)
            }
            .padding(.top, 4)
        }
        .onAppear { name = model.guest.name }
        .accessibilityIdentifier("local-profile-sheet")
    }

    private var consentRow: some View {
        HStack(alignment: .top, spacing: 10) {
            Button { agreed.toggle() } label: {
                RoundedRectangle(cornerRadius: 5)
                    .fill(agreed ? theme.accent : theme.surface)
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(agreed ? theme.accent : (touched ? theme.accent : theme.line), lineWidth: 1.5))
                    .overlay {
                        if agreed { ProfileGlyph(kind: .check, size: 15).foregroundStyle(theme.inverse) }
                    }
                    .frame(width: 20, height: 20)
                    .padding(.top, 1)
                    .frame(minWidth: 28, minHeight: 28, alignment: .topLeading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityLabel("I accept the Terms of Use and the Privacy Policy")
            .accessibilityValue(agreed ? "On" : "Off")
            .accessibilityAddTraits(agreed ? .isSelected : [])
            .accessibilityIdentifier("local-profile-consent")
            LegalLinksText()
                .font(.lexend(14.4))
                .foregroundStyle(theme.ink)
                .lineSpacing(3)
        }
    }

    private func submit() {
        touched = true
        guard problem.isEmpty, agreed else { return }
        Haptics.success()
        model.guest.accept(name: name.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

/// "I accept the Terms of Use and the Privacy Policy" with both names as links that open the
/// legal page over the sheet (markdown links in a Text, routed through `openURL`).
struct LegalLinksText: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        Text("I accept the **[Terms of Use](socialhub-legal://terms)** and the **[Privacy Policy](socialhub-legal://privacy)**")
            .tint(theme.accent)
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == LegalLink.scheme, let doc = LegalDoc(rawValue: url.host ?? "") else { return .systemAction }
                model.guest.legalDoc = doc
                return .handled
            })
    }
}

enum LegalLink {
    static let scheme = "socialhub-legal"
    static func url(_ doc: LegalDoc) -> URL { URL(string: "\(scheme)://\(doc.rawValue)")! }
    /// The Community Guidelines at a category's section (`socialhub-legal://guidelines#harassment`).
    static func url(_ doc: LegalDoc, section: String) -> URL {
        URL(string: "\(scheme)://\(doc.rawValue)#\(section)") ?? url(doc)
    }
}

/// A guest's "Edit profile": the private name only (guests have no username, 30 Nov 2026).
struct LocalRenameSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let close: () -> Void
    @State private var name = ""
    @State private var error = ""

    var body: some View {
        CompactSheet(label: "Edit profile", onClose: close) {
            Text("Edit profile")
                .font(.lexend(20, .bold))
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
            if let live = model.guest.live {
                // Live: the private name, required (web ProfilePage `OwnNamesEditor`, guest).
                LiveProfileNamesForm(live: live, guest: true, onDone: close)
                // A live guest's interests are private only (no public profile without an account).
                InterestsEditorView()
                    .padding(.top, 8)
            } else {
                fixtureRename
            }
        }
        .onAppear { name = model.guest.name }
        .accessibilityIdentifier("rename-sheet")
    }

    /// The fixtures demo: the local name only (it has no encrypted private profile).
    @ViewBuilder
    private var fixtureRename: some View {
            PrivateNameField(text: Binding(get: { name }, set: { name = $0; error = "" }),
                             error: error, identifier: "rename-name", onSubmit: save)
            Text(PrivateName.guestUsernameNote)
                .font(.lexend(13.6))
                .foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("rename-help")
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                ProfileButton(title: "Cancel", kind: .outline, identifier: "rename-cancel", action: close)
                ProfileButton(title: "Save", kind: .primary, identifier: "rename-save", action: save)
            }
            .padding(.top, 4)
    }

    private func save() {
        let problem = PrivateName.problem(name, required: true)
        guard problem.isEmpty else { error = problem; return }
        model.guest.rename(name.trimmingCharacters(in: .whitespacesAndNewlines))
        close()
        model.notify(PrivateName.savedNotice)
    }
}
