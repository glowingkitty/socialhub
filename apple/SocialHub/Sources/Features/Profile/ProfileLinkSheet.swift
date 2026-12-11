// The bottom sheet for Message on a profile opened through its profile link, on a device without
// an identity (docs/specs/profile-links.md). The profile stays behind it, blurred; the sheet
// slides up like the group invite sheet. It asks for the name you introduce yourself with and
// the Terms of Use and Privacy Policy; then the device gets a guest identity and the end-to-end
// encrypted chat opens. No account.
//
// Web counterparts: frontend/src/lib/components/ProfileLinkSheet.tsx, ProfileLinkPanel.tsx
import SwiftUI
import SocialHubKit

enum ProfileLinkStage: Equatable { case ready, starting, error }

struct ProfileLinkPanel: View {
    @Environment(\.theme) private var theme
    /// Their public name (first name) and person id (the generated avatar).
    let name: String
    let personId: String
    var avatar = ""
    let stage: ProfileLinkStage
    let error: String
    var initialName = ""
    let onStart: (String) -> Void
    let onClose: () -> Void

    @State private var own = ""
    @State private var agreed = false
    @State private var touched = false

    private var problem: String { PrivateName.problem(own, required: true) }
    private var busy: Bool { stage == .starting }
    private var incomplete: Bool { !problem.isEmpty || !agreed }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if stage == .error {
                title
                alert(error).accessibilityIdentifier("profile-link-problem")
                HStack { Spacer(); ProfileButton(title: L10n.Common.close, kind: .primary, identifier: "profile-link-close", action: onClose) }
            } else {
                VStack(spacing: 6) {
                    Avatar(path: avatar.isEmpty ? nil : avatar, size: 84, id: personId, name: name).accessibilityHidden(true)
                    title
                    Text(ProfileLinks.Sheet.note).font(.lexend(13.6)).foregroundStyle(theme.muted)
                        .accessibilityIdentifier("profile-link-note")
                }
                .frame(maxWidth: .infinity)
                LocalNameField(text: $own, invalid: touched && !problem.isEmpty, identifier: "profile-link-name", onSubmit: submit)
                    .disabled(busy)
                Text(touched && !problem.isEmpty ? problem : ProfileLinks.Sheet.help(name))
                    .font(.lexend(13.6, touched && !problem.isEmpty ? .semibold : .regular))
                    .foregroundStyle(touched && !problem.isEmpty ? theme.accent : theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                consent
                if touched && !agreed { alert(ProfileLinks.Sheet.consentError) }
                if !error.isEmpty { alert(error).accessibilityIdentifier("profile-link-error") }
                HStack(spacing: 10) {
                    Spacer(minLength: 0)
                    ProfileButton(title: busy ? L10n.Common.cancel : L10n.Profile.notNow, kind: .outline, identifier: "profile-link-cancel", action: onClose)
                    ProfileButton(title: busy ? ProfileLinks.Sheet.starting : ProfileLinks.Sheet.start, kind: .primary,
                                  identifier: "profile-link-start", action: submit)
                        .disabled(busy)
                        .opacity(incomplete || busy ? 0.6 : 1)
                }
                .padding(.top, 4)
            }
        }
        .onAppear { if own.isEmpty { own = initialName } }
        .accessibilityIdentifier("profile-link-panel")
    }

    private var title: some View {
        Text(ProfileLinks.Sheet.title(name)).font(.lexend(20, .bold)).foregroundStyle(theme.ink)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("profile-link-title")
    }

    private var consent: some View {
        HStack(alignment: .top, spacing: 10) {
            Button { agreed.toggle() } label: {
                RoundedRectangle(cornerRadius: 5)
                    .fill(agreed ? theme.accent : theme.surface)
                    .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(agreed || touched ? theme.accent : theme.line, lineWidth: 1.5))
                    .overlay { if agreed { ProfileGlyph(kind: .check, size: 15).foregroundStyle(theme.inverse) } }
                    .frame(width: 20, height: 20)
                    .padding(.top, 1)
                    .frame(minWidth: 28, minHeight: 28, alignment: .topLeading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .disabled(busy)
            .accessibilityLabel(ConsentCopy.label)
            .accessibilityValue(agreed ? L10n.Common.on : L10n.Common.off)
            .accessibilityAddTraits(agreed ? .isSelected : [])
            .accessibilityIdentifier("profile-link-consent")
            LegalLinksText().font(.lexend(14.4)).foregroundStyle(theme.ink).lineSpacing(3)
        }
    }

    private func alert(_ text: String) -> some View {
        Text(text).font(.lexend(13.6, .semibold)).foregroundStyle(theme.accent).fixedSize(horizontal: false, vertical: true)
    }

    private func submit() {
        touched = true
        guard !busy, !incomplete else { return }
        onStart(own.trimmingCharacters(in: .whitespacesAndNewlines))
    }
}

struct ProfileLinkSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.reducedMotion) private var reduced
    let personId: String
    let close: () -> Void

    @State private var stage: ProfileLinkStage = .ready
    @State private var error = ""

    private var name: String {
        let full = model.person(personId)?.name ?? ""
        let first = ProfileInfo.firstName(full)
        return first.isEmpty ? L10n.Profile.linkSheetNameFallback : first
    }

    var body: some View {
        CompactSheet(label: ProfileLinks.Sheet.title(name), connection: true, onClose: close) {
            ProfileLinkPanel(name: name, personId: personId, avatar: model.person(personId)?.avatar ?? "", stage: stage, error: error, initialName: model.guest.name,
                             onStart: start, onClose: close)
        }
        .accessibilityIdentifier("profile-link-sheet")
    }

    private func start(_ own: String) {
        error = ""
        stage = .starting
        Task { @MainActor in
            do {
                let id = try await model.startLinkChat(personId, name: own)
                Haptics.success()
                withAnimation(Motion.page(reduced: reduced)) { close() }
                model.openChat(id)
            } catch {
                let code = CoreErrors.code(error)
                self.error = ProfileLinks.problem(code)
                stage = ProfileLinks.isFinal(code) ? .error : .ready
            }
        }
    }
}
