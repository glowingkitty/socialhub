// Web counterpart: frontend/src/lib/components/PhotoConfirmation.tsx.
import SocialHubKit
import SwiftUI

struct PhotoConfirmationView: View {
    @Environment(\.theme) private var theme
    let confirmation: ProfilePhotoConfirmation
    let own: Bool
    var onAnswer: ((String, Bool) async throws -> Void)?
    var onUpdate: (() -> Void)?
    @State private var sending = false
    @State private var answered = false
    @State private var failed = false

    var body: some View {
        VStack(spacing: 6) {
            if !own, let prompt = confirmation.prompt, let onAnswer, !answered {
                Text(L10n.Profile.photoConfirmationQuestion)
                HStack(spacing: 8) {
                    choice(L10n.Common.yes, check: prompt, yes: true, onAnswer: onAnswer)
                    choice(L10n.Common.no, check: prompt, yes: false, onAnswer: onAnswer)
                }
                if failed { Text(L10n.Profile.photoConfirmationFailed) }
            }
            if confirmation.state == .notConfirmed {
                Text(L10n.Profile.photoNotConfirmed)
                if own {
                    Text(L10n.Profile.photoChooseRecent)
                    if let onUpdate {
                        ProfileButton(title: L10n.Profile.updatePhoto, kind: .outline, identifier: "profile-photo-update", action: onUpdate)
                    }
                }
            }
            if own {
                Text(confirmation.attested ? L10n.Profile.photoCheckAttested : L10n.Profile.photoCheckUnverified)
                    .font(.lexend(11))
                    .foregroundStyle(theme.muted)
            }
        }
        .font(.lexend(13))
        .foregroundStyle(theme.ink)
        .multilineTextAlignment(.center)
        .padding(.horizontal, 14)
        .padding(.vertical, own || confirmation.prompt != nil || confirmation.state == .notConfirmed ? 8 : 0)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("profile-photo-confirmation")
    }

    private func choice(_ label: String, check: String, yes: Bool,
                        onAnswer: @escaping (String, Bool) async throws -> Void) -> some View {
        ProfileButton(title: label, kind: .outline, identifier: yes ? "profile-photo-yes" : "profile-photo-no") {
            sending = true
            failed = false
            Task {
                defer { sending = false }
                do {
                    try await onAnswer(check, yes)
                    answered = true
                } catch {
                    failed = true
                }
            }
        }
        .disabled(sending)
    }
}

enum PhotoConfirmationPreview {
    static var launch: String? {
        let args = ProcessInfo.processInfo.arguments
        guard args.contains("-SHUITest"), let flag = args.firstIndex(of: "-SHPhotoConfirmationPreview"),
              args.indices.contains(flag + 1) else { return nil }
        return args[flag + 1]
    }

    @ViewBuilder
    static func view(_ variant: String) -> some View {
        let own = variant != "question"
        let attested = variant == "owner-attested"
        let state = own ? (attested ? "verified" : "not_confirmed") : "pending"
        let value: JSONValue = ["state": .string(state), "prompt": own ? .null : "example-check",
                                "local_check": attested ? "attested" : "unverified"]
        if let model = ProfilePhotoConfirmation(value) {
            VStack {
                PhotoConfirmationView(confirmation: model, own: own, onAnswer: { _, _ in }, onUpdate: {})
                Spacer()
            }
            .padding(.top, 30)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.background)
        }
    }
}
