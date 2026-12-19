// Web counterpart: frontend/src/lib/components/PhotoConfirmation.tsx.
import SocialHubKit
import SwiftUI

struct PhotoConfirmationView: View {
    @Environment(\.theme) private var theme
    let confirmation: ProfilePhotoConfirmation
    let own: Bool
    /// Where and when you met them, from this device's own data.
    var context = PhotoQuestions.Context(name: "")
    var onAnswer: ((String, PhotoQuestions.Answer) async throws -> Void)?
    var onUpdate: (() -> Void)?
    var learnMore: (() -> Void)?
    @State private var answered = false

    var body: some View {
        VStack(spacing: 6) {
            if !own, let prompt = confirmation.prompt, let onAnswer, !answered {
                PhotoQuestionView(context: context, onAnswer: { try await onAnswer(prompt, $0) },
                                  onDone: { _ in answered = true }, learnMore: learnMore)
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
        if variant == "sheet" {
            let week = Date().addingTimeInterval(-8 * 86_400)
            VStack {
                PhotoQuestionView(context: PhotoQuestions.Context(name: "Alex", place: "Café Linde", metAt: week), // i18n-ignore: preview person
                                  photo: "", personId: "acct:preview", onAnswer: { _ in }, learnMore: {})
                    .padding(.horizontal, 18)
                Spacer()
            }
            .padding(.top, 30)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.background)
        } else {
            confirmation(variant)
        }
    }

    @ViewBuilder
    private static func confirmation(_ variant: String) -> some View {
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
