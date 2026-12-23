// Settings → Privacy → What others see → Audio in public posts, a row with the current choice
// that opens the explanation and "Ask me again" in the bottom sheet. Audio in posts for Everyone (docs/specs/posting.md "Audio clips"): shows the
// account's one-time public audio decision and resets it, so the next public post with a clip asks
// again. Web counterpart: frontend/src/lib/components/PublicAudioSetting.tsx (same `privacy.*` keys).
import SwiftUI
import SocialHubKit

struct PublicAudioSettingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @State private var choice: PublicAudioChoice?
    @State private var status = ""

    private var session: LiveSession? {
        guard let live = model.guest.live, live.phase == .signedIn else { return nil }
        return live
    }

    private var value: String {
        switch choice {
        case .audio: L10n.Settings.psPublicAudioAudio
        case .transcript: L10n.Settings.psPublicAudioTranscript
        default: L10n.Settings.psPublicAudioAsk
        }
    }

    var body: some View {
        SettingsSheetRow(icon: .mic, label: L10n.Settings.psPublicAudio, value: value,
                         heading: L10n.Privacy.publicAudioTitle, identifier: "public-audio-setting") { _ in
            VStack(alignment: .leading, spacing: 12) {
                Text(choice == .audio ? L10n.Privacy.publicAudioChoseAudio
                     : choice == .transcript ? L10n.Privacy.publicAudioChoseTranscript : L10n.Privacy.publicAudioUnset)
                    .font(.lexend(15.2))
                    .foregroundStyle(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("public-audio-setting-state")
                if choice != nil {
                    Button {
                        Task { await reset() }
                    } label: {
                        Text(L10n.Privacy.publicAudioAskAgain)
                            .font(.lexend(14, .semibold))
                            .foregroundStyle(theme.ink)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 40)
                            .background(Capsule().stroke(theme.line))
                    }
                    .buttonStyle(.pressable)
                    .accessibilityIdentifier("public-audio-ask-again")
                }
                if !status.isEmpty {
                    Text(status).font(.lexend(13.6)).foregroundStyle(theme.muted)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task {
            choice = PublicAudioChoice.local(account: session?.status?.accountId)
            choice = await PublicAudioChoice.load(session: session)
        }
    }

    private func reset() async {
        choice = nil
        await PublicAudioChoice.save(nil, session: session)
        status = L10n.Privacy.saved
    }
}
