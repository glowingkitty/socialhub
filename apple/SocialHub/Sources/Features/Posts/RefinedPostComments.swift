// The refined design's comments: heading with a round close button, each comment beside the person's
// picture with its time, and one round field with emoji and a microphone (a comment is text: what was
// said goes into the field, the recording isn't sent). PostComments (PostCard.swift) uses these parts
// while the switch is on.
//
// Web counterparts: frontend/src/lib/components/PostComments.tsx (the REFINED branches), PostComments.css
import SwiftUI
import SocialHubKit

struct RefinedCommentsHead: View {
    let postID: String
    let close: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            RefinedSectionHeader(icon: .messageCircle, title: L10n.Posts.commentsHeading)
                .accessibilityIdentifier("comments-heading-\(postID)")
            if let close {
                RefinedRoundButton(icon: .x, label: L10n.Posts.a11yCloseComments, identifier: "comments-close-\(postID)", action: close)
            }
        }
    }
}

struct RefinedCommentRow<Options: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let comment: Comment
    let text: AttributedString
    @ViewBuilder let options: () -> Options

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            picture
            VStack(alignment: .leading, spacing: 1) {
                head
                Text(text)
                    .fixedSize(horizontal: false, vertical: true)
                    .help(comment.editedAt.map { EditedMark.title($0) } ?? "")
                    .accessibilityHint(comment.editedAt.map { EditedMark.title($0) } ?? "")
                    .accessibilityIdentifier("comment-text-\(comment.id)")
            }
            .font(RefinedCommentText.body)
            .foregroundStyle(theme.ink)
            .frame(maxWidth: .infinity, alignment: .leading)
            options()
        }
    }

    private var head: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(comment.author).font(RefinedText.choiceOn)
            if let created = comment.createdAt {
                TimelineView(.periodic(from: .now, by: 60)) { _ in
                    Text(PostTime.label(created: created, now: Date(), compact: true))
                        .font(RefinedText.small).foregroundStyle(theme.muted).lineLimit(1)
                }
                .accessibilityIdentifier("comment-time-\(comment.id)")
            }
        }
    }

    /// Yours, a known person's, else the one made from their key.
    private var picture: some View {
        let person = known
        return Avatar(path: person?.avatar, size: 40, id: person?.id ?? comment.authorId ?? comment.author,
                      name: person?.name ?? comment.author)
    }

    private var known: Person? {
        let me = model.state.me
        if CommentCopy.isOwn(comment, meId: me.id, meName: me.name) { return me }
        if let id = comment.authorId { return model.person(id) }
        return model.state.people.first { $0.name == comment.author }
    }
}

enum RefinedCommentText {
    static let body = Font.lexend(15, relativeTo: .subheadline)
}

/// No public comments in lockdown (docs/specs/lockdown.md LD-18): the field says why.
struct LockdownCommentField: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.refinedField) private var field
    let postID: String

    var body: some View {
        Button { _ = model.refusedInLockdown(.comment) } label: {
            Text(L10n.Posts.addComment).font(RefinedText.body).foregroundStyle(theme.muted)
                .padding(.horizontal, 18)
                .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
                .background(field ?? theme.surfaceStrong, in: Capsule())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityIdentifier("comment-off-\(postID)")
    }
}

/// The field: emoji in it, the round button beside it sends, or records while the field is empty.
struct RefinedCommentField: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.refinedField) private var field
    let postID: String
    @Binding var text: String
    let sending: Bool
    /// In the viewer's sheet: a lower emoji panel leaves room for the comments.
    var low = false
    let send: () -> Void
    @Environment(\.screenLayout) private var screen
    @FocusState private var focused: Bool
    @State private var emoji = false
    @State private var recording = false

    static let limit = 1000
    private var empty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    var body: some View {
        if recording {
            PostAudioRecorder(close: { recording = false }, recorded: take)
        } else {
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    input
                    round
                }
                if emoji {
                    EmojiPanel(onEmoji: insert, onSticker: { _ in }, stickers: false, panelHeight: panelHeight)
                        .clipShape(RoundedRectangle(cornerRadius: RefinedTokens.radius, style: .continuous))
                }
            }
        }
    }

    /// Three rows of emoji in the sheet, one on a phone held sideways; elsewhere the panel's own height.
    private var panelHeight: CGFloat? {
        low ? (screen.shortLandscape ? 150 : 240) : nil
    }

    private var input: some View {
        TextField("", text: $text, prompt: Text(L10n.Posts.addComment).foregroundStyle(theme.muted))
            .textFieldStyle(.plain)
            .font(RefinedText.body)
            .foregroundStyle(theme.ink)
            .focused($focused)
            .submitLabel(.send)
            .onSubmit(send)
            .padding(.leading, 18)
            .padding(.trailing, 50)
            .frame(minHeight: 48)
            .background(field ?? theme.surfaceStrong, in: Capsule())
            .overlay(alignment: .trailing) { emojiButton }
            .accessibilityLabel(L10n.Posts.addComment)
            .accessibilityIdentifier("comment-input-\(postID)")
            .onChange(of: text) { _, value in
                if value.count > Self.limit { text = String(value.prefix(Self.limit)) }
            }
            // The keyboard and the emoji panel take turns.
            .onChange(of: focused) { _, now in if now { emoji = false } }
    }

    private var emojiButton: some View {
        Button {
            emoji.toggle()
            focused = !emoji
        } label: {
            RefinedIcon(emoji ? .keyboard : .smile, size: 20)
                .foregroundStyle(theme.muted)
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.pressableFlat)
        .padding(.trailing, 2)
        .accessibilityLabel(L10n.Emoji.tabEmoji)
        .accessibilityValue(emoji ? L10n.Posts.a11yExpanded : L10n.Posts.a11yCollapsed)
        .accessibilityIdentifier("comment-emoji-\(postID)")
    }

    @ViewBuilder private var round: some View {
        if empty {
            RefinedRoundButton(icon: .mic, label: L10n.Composer.recordAudio, tone: .primary, size: 48,
                               identifier: "comment-record-\(postID)") {
                emoji = false
                focused = false
                recording = true
            }
        } else {
            RefinedRoundButton(icon: .send, label: L10n.Posts.a11yPostComment, tone: .primary, size: 48,
                               identifier: "comment-send-\(postID)", action: send)
                .disabled(sending)
        }
    }

    private func insert(_ character: String) {
        let next = text + character
        if next.count <= Self.limit { text = next }
    }

    /// What was said, after what is written already. The recording is removed again.
    private func take(_ clip: PreparedPostMedia, failed: Bool) {
        recording = false
        model.postDraft.files.remove(clip.id)
        guard !failed else {
            model.notify(L10n.Posts.noSpeech)
            return
        }
        let parts = [text.trimmingCharacters(in: .whitespacesAndNewlines), clip.audioTranscript?.text ?? ""]
        text = String(parts.filter { !$0.isEmpty }.joined(separator: " ").prefix(Self.limit))
        focused = true
    }
}
