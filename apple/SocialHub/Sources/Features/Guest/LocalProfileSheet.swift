// The compact name and consent sheet (opened by `GuestSession.require`; guests enter only their
// private name since 30 Nov 2026, no username) and the small sheet container it uses (the own
// name is edited in place in About me since 5 Dec 2026): bottom-anchored on
// phones, centred from 700pt, over a blurred, dimmed backdrop that closes it.
//
// Web counterparts: frontend/src/lib/components/LocalProfileForm.tsx, LocalProfileSheet.tsx,
// LocalProfileSheet.css
import SwiftUI
import SocialHubKit

/// `.local-profile-sheet`: 420pt card, 24pt corners, 20/18/16 padding.
struct CompactSheet<Content: View>: View {
    @Environment(\.theme) private var theme
    let label: String
    var maxWidth: CGFloat = 420
    var connection = false
    var keyboardTop: CGFloat? = nil
    @State private var contentHeight: CGFloat?
    @Environment(\.accessibilityReduceMotion) private var reducedMotion
    let onClose: () -> Void
    @ViewBuilder var content: () -> Content

    var body: some View {
        GeometryReader { proxy in
            let centred = !connection && proxy.size.width >= 700
            // The shell can retain its full height while a docked keyboard covers the bottom.
            let keyboardOverlap = keyboardTop.map { max(0, proxy.frame(in: .global).maxY - $0) } ?? 0
            let bottomPadding = keyboardOverlap + (centred ? 0 : 12)
            let availableHeight = max(0, proxy.size.height - bottomPadding - 12)
            ZStack(alignment: centred ? .center : .bottom) {
                Color.black.opacity(0.4)
                    .background(.ultraThinMaterial)
                    .ignoresSafeArea()
                    .onTapGesture(perform: onClose)
                    .accessibilityHidden(true)
                ScrollView {
                    VStack(alignment: .leading, spacing: 10, content: content)
                        .padding(.top, 20).padding(.horizontal, 18).padding(.bottom, 16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { contentHeight = $0 }
                }
                .scrollBounceBehavior(.basedOnSize)
                .scrollIndicators(.hidden)
                .frame(height: contentHeight.map { min($0, availableHeight) })
                .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(theme.page))
                .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
                .frame(maxWidth: min(maxWidth, proxy.size.width - 24))
                .padding(.bottom, bottomPadding)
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
            Text(L10n.Profile.usernameLabel).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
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
                .accessibilityLabel(L10n.Profile.usernameLabel)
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
    var focus: FocusState<Bool>.Binding? = nil
    var onSubmit: () -> Void = {}
    @FocusState private var fieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(PrivateName.sheetLabel).font(.lexend(13.6, .semibold)).foregroundStyle(theme.ink)
            TextField("", text: Binding(get: { text }, set: { text = String($0.prefix(PrivateName.maxLength)) }),
                      prompt: Text(PrivateName.sheetPlaceholder).foregroundStyle(theme.muted))
                .focused(focus ?? $fieldFocused)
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
    var keyboardTop: CGFloat? = nil

    @State private var name = ""
    @State private var agreed = false
    @State private var touched = false
    @FocusState private var nameFocused: Bool

    private var problem: String { PrivateName.problem(name, required: true) }

    var body: some View {
        CompactSheet(label: prompt.renewal ? L10n.Profile.localTitleRenewal : L10n.Profile.localTitle, connection: prompt.reason == .connect, keyboardTop: keyboardTop, onClose: model.guest.dismissPrompt) {
            Text(prompt.renewal ? L10n.Profile.localTitleRenewal : L10n.Profile.localTitle)
                .font(.lexend(20, .bold))
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("local-profile-title")
            Text((prompt.renewal ? L10n.Profile.localRenewalNote
                  : prompt.reason.note) + (prompt.reason == .connect ? "" : " " + L10n.Profile.localStaysOnDevice))
                .font(.lexend(13.6))
                .foregroundStyle(theme.muted)
                .lineSpacing(3)
                .accessibilityIdentifier("local-profile-note")
            LocalNameField(text: $name, invalid: touched && !problem.isEmpty, identifier: "local-profile-name", focus: $nameFocused, onSubmit: submit)
            Text(touched && !problem.isEmpty ? problem : PrivateName.sheetHelp)
                .font(.lexend(13.6, touched && !problem.isEmpty ? .semibold : .regular))
                .foregroundStyle(touched && !problem.isEmpty ? theme.accent : theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("local-profile-name-help")
            consentRow
            if touched && !agreed {
                Text(L10n.Profile.localConsentError)
                    .font(.lexend(13.6, .semibold))
                    .foregroundStyle(theme.accent)
                    .accessibilityIdentifier("local-profile-consent-error")
            }
            // Web LocalProfileForm `.local-profile-more`.
            moreLegal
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
                ProfileButton(title: L10n.Profile.notNow, kind: .outline, identifier: "local-profile-cancel", action: model.guest.dismissPrompt)
                ProfileButton(title: L10n.Common.continue, kind: .primary, identifier: "local-profile-continue", action: submit)
                    .opacity(!problem.isEmpty || !agreed ? 0.6 : 1)
            }
            .padding(.top, 4)
            if prompt.reason == .profile && model.guest.active && model.guest.isLive {
                ProfileButton(title: L10n.Onboarding.logIn, kind: .outline, identifier: "local-profile-login", fillsRow: true) {
                    nameFocused = false
                    model.guest.profileLoginOpen = true
                }
            }
        }
        .onAppear { name = model.guest.name }
        .accessibilityIdentifier("local-profile-sheet")
        .allowsHitTesting(!model.guest.profileLoginOpen)
        .accessibilityHidden(model.guest.profileLoginOpen)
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
            .accessibilityLabel(ConsentCopy.label)
            .accessibilityValue(agreed ? L10n.Common.on : L10n.Common.off)
            .accessibilityAddTraits(agreed ? .isSelected : [])
            .accessibilityIdentifier("local-profile-consent")
            LegalLinksText()
                .font(.lexend(14.4))
                .foregroundStyle(theme.ink)
                .lineSpacing(3)
        }
    }

    /// Web LocalProfileForm `.local-profile-more`: both names link to the legal page.
    private var moreLegal: Text { LegalLinksText.bold(L10n.Profile.localMoreLegal) }

    private func submit() {
        touched = true
        guard problem.isEmpty, agreed else { return }
        Haptics.success()
        model.guest.accept(name: name.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

/// "I’m 16 or older and accept the Terms of Use and the Privacy Policy" (`ConsentCopy.label`) with both names as links that open the
/// legal page over the sheet (markdown links in a Text, routed through `openURL`).
struct LegalLinksText: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        text
            .tint(theme.accent)
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == LegalLink.scheme, let doc = LegalDoc(rawValue: url.host ?? "") else { return .systemAction }
                model.guest.legalDoc = doc
                return .handled
            })
    }
}

extension LegalLinksText {
    /// `ConsentCopy.rich` with both tagged names as bold links.
    private var text: Text { LegalLinksText.bold(ConsentCopy.rich) }

    /// A message whose tags name legal pages (`<terms>`, `<guidelines>`…) as bold links.
    static func bold(_ message: String) -> Text {
        var attributed = AttributedString()
        for segment in L10n.segments(message) {
            var part = AttributedString(segment.text)
            if let tag = segment.tag, let doc = LegalDoc(rawValue: tag) {
                part.link = LegalLink.url(doc)
                part.inlinePresentationIntent = .stronglyEmphasized
            }
            attributed += part
        }
        return Text(attributed)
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

