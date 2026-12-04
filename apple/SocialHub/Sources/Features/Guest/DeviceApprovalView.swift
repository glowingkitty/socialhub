import SocialHubKit
import SwiftUI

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
            Text("Link a device").font(.lexend(22, .semibold)).accessibilityAddTraits(.isHeader)
            if let approval {
                Text("Only approve if the other screen shows this code.")
                Text(DevicePairing.formatted(approval.code)).monospaced().accessibilityLabel("Match code")
                ProfileButton(title: "Approve", kind: .primary, identifier: "pairing-approve") { submit(approval) }
                    .disabled(busy)
            } else {
                TextField("Pairing code or device link", text: $input).textFieldStyle(.roundedBorder)
                    .accessibilityIdentifier("pairing-code")
                ProfileButton(title: "Review device", kind: .primary, identifier: "pairing-review") { submit(nil) }
                    .disabled(busy || input.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let error { Text(error).font(.lexend(13)).foregroundStyle(theme.accent) }
            ProfileButton(title: "Cancel", kind: .outline, action: close)
        }
        .font(.lexend(14))
        .foregroundStyle(theme.ink)
        .padding(24)
        .frame(width: 350)
        .background(theme.surface)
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
                    model.notify("Device approved.")
                    close()
                } else {
                    approval = try await live.lookupDevicePairing(input.trimmingCharacters(in: .whitespacesAndNewlines))
                }
            } catch {
                self.error = "Couldn’t open this pairing. Check the code or get a new one."
            }
        }
    }
}
