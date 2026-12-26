// Settings → Legal → Request removal, refined: the notice form that is also public on the web at
// /removal-request.
//
// Web counterpart: frontend/src/lib/components/refined-settings/RemovalRequestForm.tsx
import SwiftUI
import SocialHubKit

struct RefinedRemovalRequestFormView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var request: RemovalRequest
    @State private var sending = false
    @State private var error = ""
    @State private var receipt: RemovalReceipt?

    init(target: CatalogRemovalTarget? = nil) {
        _request = State(initialValue: RemovalRequest(target: target))
    }

    private var reasons: [RemovalReason] {
        switch request.target?.kind {
        case nil: RemovalReason.generalReasons
        case .photo: [.imageCopyright]
        default: RemovalReason.listingReasons
        }
    }

    /// A reason as a choice row; the two long ones get a short label and line (web `SHORT_REASON`).
    private static func choice(_ reason: RemovalReason) -> RefinedChoice<RemovalReason?> {
        let glyph: SettingsGlyph = switch reason {
        case .intimateImage: .eyeOff
        case .sextortion: .shield
        case .fakeImage, .imageCopyright: .photo
        case .impersonation: .person
        case .childSafety: .heart
        case .illegalContent: .flag
        case .placeOwner: .key
        case .wrongInformation: .edit
        case .privacy: .lock
        case .other: .info
        }
        return switch reason {
        case .intimateImage:
            RefinedChoice<RemovalReason?>(reason, glyph, L10n.Requests.psReasonIntimate, detail: L10n.Requests.psReasonIntimateDetail, name: reason.label)
        case .sextortion:
            RefinedChoice<RemovalReason?>(reason, glyph, L10n.Requests.psReasonSextortion, detail: L10n.Requests.psReasonSextortionDetail, name: reason.label)
        default:
            RefinedChoice<RemovalReason?>(reason, glyph, reason.label)
        }
    }

    private var emailLabel: String {
        request.target == nil ? RemovalRequestCopy.emailLabel : L10n.Requests.removalEmailOptional
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let receipt { received(receipt) } else { form }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("removal-request-form")
    }

    private func received(_ receipt: RemovalReceipt) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(RemovalRequestCopy.receivedTitle).font(RefinedText.groupTitle).foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(request.target != nil && request.email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                     ? L10n.Requests.catalogRemovalReceived : RemovalRequestCopy.receivedBody)
                    .font(RefinedText.value).foregroundStyle(theme.ink)
                Text(RemovalRequestCopy.reference(receipt.id)).font(RefinedText.caption).foregroundStyle(theme.ink)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("removal-reference")
                if request.target == nil || !request.email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(RemovalRequestCopy.emailed).font(RefinedText.small).foregroundStyle(theme.muted)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: RefinedTokens.radius, style: .continuous))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("removal-receipt")
            if request.target == nil {
                RefinedSmallButton(title: RemovalRequestCopy.another, identifier: "removal-request-another") {
                    request = RemovalRequest(email: request.email)
                    error = ""
                    self.receipt = nil
                }
            }
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(request.target == nil ? L10n.Requests.psRemovalIntro : L10n.Requests.catalogRemovalIntro).font(RefinedText.value).foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            if request.target == nil {
                Text(RemovalRequestCopy.danger).font(RefinedText.small).foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                field(RemovalRequestCopy.aboutLabel, hint: RemovalRequestCopy.aboutHint, text: $request.about,
                      limit: RemovalRequestCopy.aboutLimit, lines: 2...4, identifier: "removal-about")
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(RemovalRequestCopy.reasonLegend).font(RefinedText.caption).foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                RefinedSettingsChoices(label: RemovalRequestCopy.reasonLegend, options: reasons.map(Self.choice),
                                       selection: request.reason,
                                       identify: { "removal-reason-\($0?.rawValue ?? "")" }) { request.reason = $0 }
            }
            field(RemovalRequestCopy.whyLabel, hint: RemovalRequestCopy.whyHint, text: $request.explanation,
                  limit: RemovalRequestCopy.whyLimit, lines: 4...10, identifier: "removal-why")
            emailField
            // The statement stays readable in full; the switch confirms it.
            Text(RemovalRequestCopy.goodFaith).font(RefinedText.small).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            RefinedCard {
                RefinedSettingsSwitch(.shield, L10n.Requests.psGoodFaithConfirm, isOn: request.goodFaith,
                                  identifier: "removal-good-faith", name: RemovalRequestCopy.goodFaith) { request.goodFaith = $0 }
            }
            (Text(RemovalRequestCopy.retention + " ") + Text(L10n.Requests.privacyPolicy).underline())
                .font(RefinedText.small).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .onTapGesture { model.guest.legalDoc = .privacy }
                .accessibilityAddTraits(.isLink)
            if !error.isEmpty {
                Text(error).font(RefinedText.value).foregroundStyle(theme.error)
                    .accessibilityIdentifier("removal-error")
            }
            RefinedSmallButton(title: sending ? RemovalRequestCopy.sending : RemovalRequestCopy.send, kind: .primary, wide: true,
                               identifier: "removal-request-send") { submit() }
                .disabled(!request.isReady || sending)
        }
    }

    private var emailField: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(emailLabel).font(RefinedText.caption).foregroundStyle(theme.ink)
            Text(RemovalRequestCopy.emailHint).font(RefinedText.small).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            TextField("", text: $request.email)
                .font(RefinedText.body)
                .foregroundStyle(theme.ink)
                #if os(iOS)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled()
                .padding(10)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityLabel(emailLabel)
                .accessibilityHint(RemovalRequestCopy.emailHint)
                .accessibilityIdentifier("removal-email")
        }
    }

    private func field(_ label: String, hint: String, text: Binding<String>, limit: Int, lines: ClosedRange<Int>,
                       identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(RefinedText.caption).foregroundStyle(theme.ink)
            Text(hint).font(RefinedText.small).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            TextField("", text: text, axis: .vertical)
                .font(RefinedText.body)
                .foregroundStyle(theme.ink)
                .lineLimit(lines)
                .padding(10)
                .background(theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                .accessibilityLabel(label)
                .accessibilityHint(hint)
                .accessibilityIdentifier(identifier)
                .onChange(of: text.wrappedValue) { _, value in
                    if value.count > limit { text.wrappedValue = String(value.prefix(limit)) }
                }
        }
    }

    private func submit() {
        guard request.isReady, !sending else { return }
        sending = true
        error = ""
        let sent = request
        Task { @MainActor in
            do {
                receipt = try await model.sendRemovalRequest(sent)
            } catch {
                self.error = RemovalRequestCopy.failure(error)
            }
            sending = false
        }
    }
}
