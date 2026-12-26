// "Who can see this post?" (change the audience of one's own post, in any direction) and
// "Stop sharing this post by link?", as custom SocialHub dialogs on the post dialog card.
//
// Web counterparts: frontend/src/lib/components/PostAudienceDialog.tsx, ReportDialog.css
// (.audience-choice), frontend/src/lib/components/PostCard.tsx (StopSharingDialog),
// frontend/src/lib/components/AudienceIcon.tsx (the icon beside each choice)
import SwiftUI
import SocialHubKit

struct PostAudienceDialog: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let current: String
    let close: () -> Void
    let change: (String) async throws -> Void
    @State private var choice: String
    @State private var saving = false
    @State private var error = ""

    init(current: String, close: @escaping () -> Void, change: @escaping (String) async throws -> Void) {
        self.current = current
        self.close = close
        self.change = change
        _choice = State(initialValue: current)
    }

    private var changed: Bool { choice != current }

    var body: some View {
        PostDialogCard(label: PostAudienceCopy.label, identifier: "post-audience-dialog", close: { if !saving { close() } }) {
            PostDialogTitle(text: PostAudienceCopy.title)
            VStack(alignment: .leading, spacing: 2) {
                ForEach(PostAudienceCopy.choices) { item in
                    AudienceChoiceRow(choice: item, selected: choice == item.value) { choice = item.value }
                        .accessibilityIdentifier("post-audience-\(item.value)")
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(PostAudienceCopy.legend)
            if changed {
                Text(PostAudienceCopy.note(from: current, to: choice))
                    .font(.lexend(13.6)).foregroundStyle(theme.muted).lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 12)
                    .accessibilityIdentifier("post-audience-note")
            }
            if !error.isEmpty {
                Text(error)
                    .font(.lexend(14.4)).foregroundStyle(Color.hex(0xc62f2f))
                    .padding(.top, 10)
                    .accessibilityIdentifier("post-audience-error")
            }
        } actions: {
            ChatDialogButton(title: PostAudienceCopy.cancel, identifier: "post-audience-cancel", action: close)
                .disabled(saving)
            ChatDialogButton(title: saving ? (choice == "public" ? PostAudienceCopy.checking : PostAudienceCopy.saving) : PostAudienceCopy.change,
                             kind: .primary, identifier: "post-audience-change") { submit() }
                .disabled(!changed || saving)
                .opacity(!changed || saving ? 0.5 : 1)
        }
    }

    private func submit() {
        guard changed, !saving else { return }
        if choice == "public", model.refusedInLockdown(.post, again: { submit() }) { return }
        saving = true
        error = ""
        let next = choice
        Task { @MainActor in
            do {
                try await change(next)
                close()
            } catch {
                self.error = PostAudienceCopy.failure(error)
                saving = false
            }
        }
    }
}

/// A radio row with the choice's name and its hint (web `.report-reason.audience-choice`).
private struct AudienceChoiceRow: View {
    @Environment(\.theme) private var theme
    let choice: AudienceChoice
    let selected: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            HStack(alignment: .top, spacing: 10) {
                ZStack {
                    Circle().strokeBorder(selected ? theme.accent : theme.muted, lineWidth: 1.5)
                    if selected { Circle().fill(theme.accent).padding(4) }
                }
                .frame(width: 18, height: 18)
                .padding(.top, 2)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        // The one audience icon language (Design/AudienceIconView.swift).
                        if let kind = AudienceKind(audience: choice.value) { AudienceIconView(kind: kind, size: 16) }
                        Text(choice.label).font(.lexend(15.2, .bold))
                    }
                    .foregroundStyle(theme.ink)
                    Text(choice.hint).font(.lexend(13)).foregroundStyle(theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8).padding(.vertical, 7)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel("\(choice.label), \(choice.hint)")
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .audienceGlyphHook(AudienceKind(audience: choice.value))
    }
}

/// Stops every share link of one's own post; it is encrypted again with a new key.
struct StopSharingDialog: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let close: () -> Void
    let confirm: () async throws -> Void
    @State private var stopping = false

    var body: some View {
        PostDialogCard(label: ShareLinkCopy.stopLabel, identifier: "post-stop-sharing-dialog", close: { if !stopping { close() } }) {
            PostDialogTitle(text: ShareLinkCopy.stopTitle)
            Text(ShareLinkCopy.stopBody)
                .font(.lexend(13.6)).foregroundStyle(theme.muted).lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("post-stop-sharing-body")
        } actions: {
            ChatDialogButton(title: ShareLinkCopy.keep, identifier: "post-stop-sharing-keep", action: close)
                .disabled(stopping)
            ChatDialogButton(title: stopping ? ShareLinkCopy.stopping : ShareLinkCopy.stop, kind: .primary,
                             identifier: "post-stop-sharing-confirm") {
                guard !stopping else { return }
                stopping = true
                Task { @MainActor in
                    do {
                        try await confirm()
                        close()
                    } catch {
                        stopping = false
                        model.notify(ShareLinkCopy.stopFailed)
                    }
                }
            }
            .disabled(stopping)
            .opacity(stopping ? 0.6 : 1)
        }
    }
}
