// A routine photo question (SocialHubKit PhotoQuestions.swift): the short explainer with "Learn
// more" (the privacy policy's profile photo section), the photo, the question with where and when
// you met (worked out on this device) and three answers. Used in the sheet opened from the
// notification and on the person's profile.
//
// Web counterparts: frontend/src/lib/components/PhotoQuestion.tsx and PhotoQuestionSheet.tsx.
import SocialHubKit
import SwiftUI

struct PhotoQuestionView: View {
    @Environment(\.theme) private var theme
    let context: PhotoQuestions.Context
    var photo: String? = nil
    var personId: String? = nil
    let onAnswer: (PhotoQuestions.Answer) async throws -> Void
    var onDone: ((PhotoQuestions.Answer) -> Void)? = nil
    /// Opens the privacy policy at its profile photo section.
    var learnMore: (() -> Void)? = nil
    @State private var sending = false
    @State private var failed = false
    @State private var done = false

    var body: some View {
        VStack(spacing: 12) {
            if done {
                Text(L10n.Notifications.photoQuestionThanks)
                    .accessibilityIdentifier("photo-question-thanks")
            } else {
                Text(PhotoQuestions.explainer(context))
                    .font(.lexend(12.5))
                    .foregroundStyle(theme.muted)
                if let learnMore {
                    Button(action: learnMore) {
                        Text(L10n.Notifications.photoQuestionLearnMore).font(.lexend(12.5)).underline().foregroundStyle(theme.accent)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("photo-question-learn-more")
                }
                if let photo {
                    Avatar(path: photo, size: 168, id: personId, name: context.name)
                        .accessibilityLabel(PhotoQuestions.photoLabel(context))
                        .accessibilityAddTraits(.isImage)
                }
                Text(PhotoQuestions.question(context, now: Date()))
                    .font(.lexend(14, .semibold))
                    .accessibilityIdentifier("photo-question-text")
                ViewThatFits {
                    HStack(spacing: 8) { buttons }
                    VStack(spacing: 8) { buttons }
                }
                if failed { Text(L10n.Notifications.photoQuestionFailed).accessibilityIdentifier("photo-question-failed") }
            }
        }
        .font(.lexend(13))
        .foregroundStyle(theme.ink)
        .multilineTextAlignment(.center)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("photo-question")
    }

    @ViewBuilder private var buttons: some View {
        ForEach(PhotoQuestions.Answer.allCases, id: \.self) { answer in
            Button { send(answer) } label: {
                Label(answer.title, systemImage: icon(answer))
                    .font(.lexend(14.4, .medium))
                    .foregroundStyle(answer == .yes ? theme.inverse : theme.ink)
                    .padding(.vertical, 11).padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .background(Capsule().fill(answer == .yes ? theme.ink : Color.clear))
                    .overlay(Capsule().strokeBorder(theme.line, lineWidth: answer == .yes ? 0 : 1))
            }
            .buttonStyle(.pressable)
            .disabled(sending)
            .accessibilityIdentifier("photo-question-\(answer.rawValue)")
        }
    }

    private func icon(_ answer: PhotoQuestions.Answer) -> String {
        switch answer {
        case .yes: "checkmark"
        case .no: "xmark"
        case .unsure: "questionmark.circle"
        }
    }

    private func send(_ answer: PhotoQuestions.Answer) {
        guard !sending else { return }
        sending = true
        failed = false
        Task {
            defer { sending = false }
            do {
                try await onAnswer(answer)
                done = true
                onDone?(answer)
            } catch {
                failed = true
            }
        }
    }
}

/// The question in the app's bottom sheet (a tap on the notification).
struct PhotoQuestionSheet: View {
    @Environment(AppModel.self) private var model
    let question: PhotoQuestionScheduler.Presented
    let close: () -> Void

    var body: some View {
        BottomSheet(title: L10n.Notifications.photoQuestionTitle, identifier: "photo-question-sheet", close: close) {
            PhotoQuestionView(context: question.context, photo: question.photo,
                              personId: LiveMirror.personPrefix + question.person,
                              onAnswer: { try await PhotoQuestionScheduler.shared.answer(person: question.person, check: question.check, $0) },
                              onDone: { _ in
                                  Task {
                                      try? await Task.sleep(for: .milliseconds(1200))
                                      close()
                                  }
                              },
                              learnMore: { model.guest.openLegal(.privacy, section: PhotoQuestions.learnMoreSection) })
                .padding(.vertical, 8)
        }
    }
}
