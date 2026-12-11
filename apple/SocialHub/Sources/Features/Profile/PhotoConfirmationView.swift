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
                Text("Does this photo look like them?")
                HStack(spacing: 8) {
                    choice("Yes", check: prompt, yes: true, onAnswer: onAnswer)
                    choice("No", check: prompt, yes: false, onAnswer: onAnswer)
                }
                if failed { Text("We couldn’t save your answer. Try again.") }
            }
            if confirmation.state == .notConfirmed {
                Text("Photo not confirmed")
                if own {
                    Text("Choose a recent photo that clearly looks like you.")
                    if let onUpdate {
                        ProfileButton(title: "Update photo", kind: .outline, identifier: "profile-photo-update", action: onUpdate)
                    }
                }
            }
            if own {
                Text(confirmation.attested ? "On-device check attested" : "On-device check unverified")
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
