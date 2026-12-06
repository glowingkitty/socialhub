// Settings → Privacy and security → Read receipts (docs/specs/chat-receipts.md): the default for
// one-to-one chats, off unless turned on (docs/reports/read-receipts-default.md). Each chat can
// differ in its chat info; groups have one setting for everyone.
// Web counterpart: frontend/src/lib/components/ReadReceiptSettings.tsx.
import SwiftUI
import SocialHubKit

struct ReadReceiptSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var on: Bool?
    @State private var status = ""

    static let help = "Off by default. In a one-to-one chat they show only when you both have them on: turn them off and you won’t see others’ either. Each chat can have its own choice in its info; groups have one setting for everyone. “Delivered” always shows. Receipts are end-to-end encrypted."

    var body: some View {
        if model.guest.isLive {
            VStack(alignment: .leading, spacing: 8) {
                Text("Read receipts")
                    .font(.lexend(15.2, .bold))
                    .foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                SettingsCheckbox(title: "Show when I’ve read messages", on: on ?? false, disabled: on == nil,
                                 identifier: "read-receipts-default") { next in
                    Task { await change(next) }
                }
                Text(Self.help)
                    .font(.lexend(12.8))
                    .foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                if !status.isEmpty {
                    Text(status).font(.lexend(12.8)).foregroundStyle(theme.muted)
                        .accessibilityIdentifier("read-receipts-status")
                }
            }
            .padding(.top, 18)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("read-receipt-settings")
            .task {
                do { on = try await model.guest.live?.readReceiptDefault() } catch {
                    status = CoreErrors.message(error, fallback: "Couldn’t load this setting.")
                }
            }
        }
    }

    private func change(_ next: Bool) async {
        let before = on
        on = next
        status = ""
        do {
            try await model.guest.live?.setReadReceipts(scope: "default", chatId: nil, on: next)
            status = "Saved."
        } catch {
            on = before
            status = CoreErrors.message(error, fallback: "Couldn’t save the setting.")
        }
    }
}
