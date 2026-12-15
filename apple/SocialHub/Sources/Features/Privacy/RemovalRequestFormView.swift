// Removal request form (DSA Art. 16 notice and action; owner decision 6 Dec 2026, fix 7;
// docs/specs/removal-requests.md): Settings → Request removal of content. Anyone can send one,
// signed in or not: what it is about, the reason, an explanation, a contact email (used only to
// answer) and the statement of good faith; then the confirmation of receipt with its reference.
// It goes through the shared core (`removal_request`) like the web; the fixture demo answers
// locally like the web's fixture backend. The web also serves it publicly at /removal-request.
//
// Web counterparts: frontend/src/lib/components/RemovalRequestForm.tsx, RemovalRequestForm.css,
// frontend/src/lib/components/AppShell.tsx (Settings group "removal"),
// frontend/src/lib/backend/real.ts and fixtures.ts (removalRequest)
import SwiftUI
import SocialHubKit

extension AppModel {
    /// Sends a removal request through the core (no account needed), or answers like the server
    /// in the fixture demo (nothing is sent).
    func sendRemovalRequest(_ request: RemovalRequest) async throws -> RemovalReceipt {
        if let live = guest.live { return try await live.removalRequest(request) }
        try? await Task.sleep(for: .milliseconds(350))
        return RemovalReceipt(id: UUID().uuidString.lowercased())
    }
}

struct RemovalRequestFormView: View {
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
                Text(RemovalRequestCopy.receivedTitle).font(.lexend(18, .bold)).foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                Text(request.target != nil && request.email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                     ? L10n.Requests.catalogRemovalReceived : RemovalRequestCopy.receivedBody)
                    .font(.lexend(15)).foregroundStyle(theme.ink)
                Text(RemovalRequestCopy.reference(receipt.id)).font(.lexend(15, .semibold)).foregroundStyle(theme.ink)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("removal-reference")
                if request.target == nil || !request.email.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(RemovalRequestCopy.emailed).font(.lexend(13.6)).foregroundStyle(theme.muted)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.surfaceSoft))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("removal-receipt")
            if request.target == nil {
                ChatDialogButton(title: RemovalRequestCopy.another, identifier: "removal-request-another") {
                    request = RemovalRequest(email: request.email)
                    error = ""
                    self.receipt = nil
                }
            }
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(request.target == nil ? RemovalRequestCopy.intro : L10n.Requests.catalogRemovalIntro).font(.lexend(15)).foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            if request.target == nil {
                Text(RemovalRequestCopy.danger).font(.lexend(13.6)).foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                field(RemovalRequestCopy.aboutLabel, hint: RemovalRequestCopy.aboutHint, text: $request.about,
                      limit: RemovalRequestCopy.aboutLimit, lines: 2...4, identifier: "removal-about")
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(RemovalRequestCopy.reasonLegend).font(.lexend(15, .semibold)).foregroundStyle(theme.ink)
                    .padding(.bottom, 4)
                    .accessibilityAddTraits(.isHeader)
                ForEach(reasons, id: \.self) { reason in
                    CheckRow(label: reason.label, round: true, selected: request.reason == reason) { request.reason = reason }
                        .accessibilityIdentifier("removal-reason-\(reason.rawValue)")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(RemovalRequestCopy.reasonLegend)
            field(RemovalRequestCopy.whyLabel, hint: RemovalRequestCopy.whyHint, text: $request.explanation,
                  limit: RemovalRequestCopy.whyLimit, lines: 4...10, identifier: "removal-why")
            emailField
            CheckRow(label: RemovalRequestCopy.goodFaith, round: false, selected: request.goodFaith) { request.goodFaith.toggle() }
                .accessibilityIdentifier("removal-good-faith")
            (Text(RemovalRequestCopy.retention + " ") + Text(L10n.Requests.privacyPolicy).underline())
                .font(.lexend(13.6)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .onTapGesture { model.guest.legalDoc = .privacy }
                .accessibilityAddTraits(.isLink)
            if !error.isEmpty {
                Text(error).font(.lexend(14.4)).foregroundStyle(Color.hex(0xc62f2f))
                    .accessibilityIdentifier("removal-error")
            }
            HStack {
                Spacer()
                ChatDialogButton(title: sending ? RemovalRequestCopy.sending : RemovalRequestCopy.send, kind: .primary,
                                 identifier: "removal-request-send") { submit() }
                    .disabled(!request.isReady || sending)
                    .opacity(!request.isReady || sending ? 0.5 : 1)
            }
        }
    }

    private var emailField: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(emailLabel).font(.lexend(15, .semibold)).foregroundStyle(theme.ink)
            Text(RemovalRequestCopy.emailHint).font(.lexend(13.6)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            TextField("", text: $request.email)
                .font(.lexend(16))
                .foregroundStyle(theme.ink)
                #if os(iOS)
                .textContentType(.emailAddress)
                .keyboardType(.emailAddress)
                .textInputAutocapitalization(.never)
                #endif
                .autocorrectionDisabled()
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.surfaceSoft))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                .accessibilityLabel(emailLabel)
                .accessibilityHint(RemovalRequestCopy.emailHint)
                .accessibilityIdentifier("removal-email")
        }
    }

    private func field(_ label: String, hint: String, text: Binding<String>, limit: Int, lines: ClosedRange<Int>,
                       identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.lexend(15, .semibold)).foregroundStyle(theme.ink)
            Text(hint).font(.lexend(13.6)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
            TextField("", text: text, axis: .vertical)
                .font(.lexend(16))
                .foregroundStyle(theme.ink)
                .lineLimit(lines)
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.surfaceSoft))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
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

/// A custom radio (round) or checkbox (square) row: an 18pt mark that fills with the accent.
private struct CheckRow: View {
    @Environment(\.theme) private var theme
    let label: String
    let round: Bool
    let selected: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    if round {
                        Circle().strokeBorder(selected ? theme.accent : theme.muted, lineWidth: 1.5)
                        if selected { Circle().fill(theme.accent).padding(4) }
                    } else {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .fill(selected ? theme.accent : Color.clear)
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(selected ? theme.accent : theme.muted, lineWidth: 1.5)
                        if selected {
                            Image(systemName: "checkmark").font(.system(size: 11, weight: .bold)).foregroundStyle(theme.inverse)
                        }
                    }
                }
                .frame(width: 18, height: 18)
                .padding(.top, 1)
                Text(label).font(.lexend(15.2)).foregroundStyle(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(label)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
