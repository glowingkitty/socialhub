import SocialHubKit
import SwiftUI
// Web counterpart: frontend/src/lib/backend/AccountGate.tsx (PairCodeEntry, ApprovePairing; `onboarding.*` keys).

struct DeviceApprovalView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var input: String
    @State private var approval: PairingApproval?
    @State private var busy = false
    @State private var error: String?
    let close: () -> Void

    init(code: String, close: @escaping () -> Void) {
        _input = State(initialValue: code)
        self.close = close
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.Onboarding.linkADevice).font(.lexend(22, .semibold)).accessibilityAddTraits(.isHeader)
            if let approval {
                Text(L10n.Onboarding.approveNoteApp)
                Text(DevicePairing.formatted(approval.code)).monospaced().accessibilityLabel(L10n.Onboarding.a11yMatchCode)
                ProfileButton(title: L10n.Onboarding.approve, kind: .primary, identifier: "pairing-approve") { submit(approval) }
                    .disabled(busy)
            } else {
                TextField(L10n.Onboarding.pairingCodeLabel, text: $input).textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("pairing-code")
                ProfileButton(title: L10n.Onboarding.reviewDevice, kind: .primary, identifier: "pairing-review") { submit(nil) }
                    .disabled(busy || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let error { Text(error).font(.lexend(13)).foregroundStyle(theme.accent) }
            ProfileButton(title: L10n.Common.cancel, kind: .outline, action: close)
        }
        .font(.lexend(14))
        .foregroundStyle(theme.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func submit(_ review: PairingApproval?) {
        guard let live = model.guest.live, !busy else { return }
        busy = true
        error = nil
        Task {
            defer { busy = false }
            do {
                if let review {
                    try await live.approveDevicePairing(review)
                    model.notify(L10n.Onboarding.deviceApprovedShort)
                    close()
                } else {
                    approval = try await live.lookupDevicePairing(input.trimmingCharacters(in: .whitespacesAndNewlines))
                }
            } catch {
                self.error = L10n.Onboarding.pairingOpenFailed
            }
        }
    }
}
