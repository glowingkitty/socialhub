// Write a message request (docs/specs/message-requests.md): a short text-only first message to
// someone you haven't met, from their profile's Message button. It is end-to-end encrypted to them
// in the shared Rust core; they decide whether to reply. One request per person. "Message <name>",
// the helper, "First message" with an "N/500" counter (the trimmed text's characters, as the core
// counts), the server's refusals in words, then "Request sent. <name> will see your message and
// choose whether to reply." with Done.
//
// Web counterparts: frontend/src/lib/components/MessageRequestSheet.tsx, MessageRequestSheet.css,
// frontend/src/lib/pages/ProfilePage.tsx (sendMessageRequest)
import SwiftUI
import SocialHubKit

struct MessageRequestSheet: View {
    @Environment(\.theme) private var theme
    let name: String
    let onSend: (String) async throws -> Void
    let onClose: () -> Void

    @State private var text = ""
    @State private var sending = false
    @State private var sent = false
    @State private var error = ""
    @FocusState private var focused: Bool

    private var count: Int { text.trimmingCharacters(in: .whitespacesAndNewlines).unicodeScalars.count }
    private var tooLong: Bool { count > MessageRequestText.maxChars }
    private var canSend: Bool { count > 0 && !tooLong && !sending }

    var body: some View {
        ProfileDialog(label: MessageRequestCopy.sheetTitle(name), maxWidth: 480, onClose: { if !sending { onClose() } }) {
            Text(MessageRequestCopy.sheetTitle(name))
                .font(.lexend(18.4, .bold))
                .foregroundStyle(theme.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("message-request-title")
            if sent {
                Text(MessageRequestCopy.sentStatus(name))
                    .font(.lexend(14.4))
                    .foregroundStyle(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("message-request-sent")
            } else {
                Text(MessageRequestCopy.helper)
                    .font(.lexend(14.4))
                    .foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                VStack(alignment: .leading, spacing: 6) {
                    Text(MessageRequestCopy.fieldLabel)
                        .font(.lexend(14.4, .semibold))
                        .foregroundStyle(theme.ink)
                    TextField("", text: Binding(get: { text }, set: { text = String($0.prefix(MessageRequestText.maxChars * 2)); error = "" }),
                              axis: .vertical)
                        .font(.lexend(16))
                        .foregroundStyle(theme.ink)
                        .lineLimit(4...8)
                        .textFieldStyle(.plain)
                        .focused($focused)
                        .disabled(sending)
                        .padding(10)
                        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.surfaceSoft))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(tooLong ? theme.accent : theme.line, lineWidth: 1))
                        .accessibilityLabel(MessageRequestCopy.fieldLabel)
                        .accessibilityHint(MessageRequestCopy.helper)
                        .accessibilityIdentifier("message-request-input")
                    Text("\(count)/\(MessageRequestText.maxChars)")
                        .font(.lexend(12.8, tooLong ? .semibold : .regular))
                        .foregroundStyle(tooLong ? theme.accent : theme.muted)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .accessibilityIdentifier("message-request-count")
                }
                if !error.isEmpty {
                    Text(error)
                        .font(.lexend(13.6, .semibold))
                        .foregroundStyle(theme.accent)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("message-request-error")
                }
            }
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                ProfileButton(title: sent ? "Done" : "Cancel", kind: .outline,
                              identifier: sent ? "message-request-done" : "message-request-cancel", action: onClose)
                if !sent {
                    ProfileButton(title: sending ? MessageRequestCopy.sending : MessageRequestCopy.send, kind: .primary,
                                  identifier: "message-request-send", action: send)
                        .disabled(!canSend)
                        .opacity(canSend ? 1 : 0.6)
                }
            }
        }
        .onAppear { focused = true }
        .accessibilityIdentifier("message-request-sheet")
    }

    private func send() {
        guard canSend, !sent else { return }
        sending = true
        error = ""
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        Task { @MainActor in
            do {
                try await onSend(message)
                sent = true
                Haptics.success()
                AccessibilityNotification.Announcement(MessageRequestCopy.sentStatus(name)).post()
            } catch let failure {
                error = MessageRequestCopy.error((failure as? CoreError)?.raw ?? String(describing: failure))
                AccessibilityNotification.Announcement(error).post()
            }
            sending = false
        }
    }
}

/// The bare sheet for UI tests (web tests/components/message-request-cards.spec.ts "the sheet
/// counts to 500 …"): `-SHMessageRequestSheetPreview default|failing` (failing refuses with
/// `message_requests_off`).
enum MessageRequestSheetPreview {
    static let launch: String? = {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-SHUITest"), let index = arguments.firstIndex(of: "-SHMessageRequestSheetPreview"),
              arguments.indices.contains(index + 1) else { return nil }
        return arguments[index + 1]
    }()
}

struct MessageRequestSheetPreviewLayer: View {
    @Environment(\.theme) private var theme
    let variant: String
    @State private var action = ""

    var body: some View {
        ZStack {
            theme.page.ignoresSafeArea()
            MessageRequestSheet(name: "Jonas", onSend: { text in
                if variant == "failing" { throw CoreError("403: message_requests_off") }
                action = "send:\(text)"
            }, onClose: { action = "close" })
            Text(action)
                .font(.lexend(1))
                .opacity(0.01)
                .accessibilityIdentifier("preview-action")
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
    }
}
