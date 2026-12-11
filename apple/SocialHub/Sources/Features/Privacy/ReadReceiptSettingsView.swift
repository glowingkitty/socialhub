// Settings → Privacy and security → Read receipts (docs/specs/chat-receipts.md): the default for
// one-to-one chats, off unless turned on (docs/reports/read-receipts-default.md). Each chat can
// differ in its chat info; groups have one setting for everyone.
// Web counterpart: frontend/src/lib/components/ReadReceiptSettings.tsx.
import SwiftUI
import SocialHubKit
// Web counterpart: frontend/src/lib/components/ReadReceiptSettings.tsx (same `privacy.*` keys).

struct ReadReceiptSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var on: Bool?
    @State private var status = ""

    static var help: String { L10n.Privacy.readReceiptsHelp }

    var body: some View {
        if model.guest.isLive {
            VStack(alignment: .leading, spacing: 8) {
                Text(L10n.Privacy.readReceiptsTitle)
                    .font(.lexend(15.2, .bold))
                    .foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader)
                SettingsCheckbox(title: L10n.Privacy.readReceiptsToggle, on: on ?? false, disabled: on == nil,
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
                    status = CoreErrors.message(error, fallback: L10n.Privacy.loadSettingFailed)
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
            status = L10n.Privacy.saved
        } catch {
            on = before
            status = CoreErrors.message(error, fallback: L10n.Privacy.saveSettingFailed)
        }
    }
}
