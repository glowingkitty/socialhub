// Settings → Privacy → What others see → Read receipts (docs/specs/chat-receipts.md): the default for
// one-to-one chats, off unless turned on (docs/reports/read-receipts-default.md). Each chat can
// differ in its chat info; groups have one setting for everyone.
// Web counterpart: frontend/src/lib/components/ReadReceiptSettings.tsx.
import SwiftUI
import SocialHubKit

struct ReadReceiptSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var on: Bool?
    @State private var status = ""

    static var help: String { L10n.Privacy.readReceiptsHelp }

    var body: some View {
        if model.guest.isLive {
            VStack(spacing: 0) {
                SettingsSwitchRow(.seen, L10n.Settings.psReadReceipts, detail: L10n.Settings.psReadReceiptsDetail,
                                  isOn: on ?? false, disabled: on == nil, identifier: "read-receipts-default") { next in
                    Task { await change(next) }
                }
                SettingsRowStatus(text: status, identifier: "read-receipts-status")
            }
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
