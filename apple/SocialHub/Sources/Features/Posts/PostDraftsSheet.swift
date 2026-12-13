// The list of unfinished posts (docs/specs/posting.md "Drafts"): open one, start another, delete.
// An account's drafts are end-to-end encrypted and synced to its devices; the demo keeps them on
// this device (copy "this device" instead of the web's "this browser", an allowed difference).
//
// Web counterpart: frontend/src/lib/components/PostDrafts.tsx
import SocialHubKit
import SwiftUI

struct PostDraftsSheet: View {
    @Environment(\.theme) private var theme
    let load: () async throws -> [PostDraftSummary]
    let synced: Bool
    /// The draft open in the composer now.
    let current: String?
    /// Attachments are still uploading or being prepared: switching waits.
    let busy: Bool
    /// The composer holds something: "New draft" keeps it as a draft and starts an empty one.
    let canStartNew: Bool
    let open: (String) async throws -> Void
    let delete: (String) async throws -> Void
    let startNew: () async throws -> Void
    let close: () -> Void

    @State private var drafts: [PostDraftSummary]?
    @State private var error = ""
    @State private var working = ""
    @State private var confirm = ""

    private var locked: Bool { !working.isEmpty }

    var body: some View {
        BottomSheet(title: L10n.Composer.draftsTitle, detents: true, closeDisabled: locked,
                    closeIdentifier: "post-drafts-close", close: close) {
            VStack(alignment: .leading, spacing: 8) {
                Text(synced ? L10n.Composer.draftsSynced : L10n.Composer.draftsLocalDevice)
                    .font(.lexend(13.6)).foregroundStyle(theme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.bottom, 12)
                    .accessibilityIdentifier("post-drafts-note")
                if drafts == nil && error.isEmpty {
                    Text(L10n.Composer.draftsLoading).font(.lexend(14)).foregroundStyle(theme.muted)
                }
                if let drafts {
                    if drafts.isEmpty {
                        Text(L10n.Composer.draftsEmpty).font(.lexend(14)).foregroundStyle(theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        VStack(alignment: .leading, spacing: 12) {
                            ForEach(drafts) { draft in row(draft) }
                        }
                    }
                }
                if busy {
                    Text(L10n.Composer.draftWaitUploads).font(.lexend(13.6)).foregroundStyle(theme.muted)
                        .padding(.top, 12)
                        .accessibilityIdentifier("post-drafts-busy")
                }
                if !error.isEmpty {
                    Text(error).font(.lexend(13.6)).foregroundStyle(theme.accent)
                        .padding(.top, 12)
                        .accessibilityIdentifier("post-drafts-error")
                }
                if canStartNew {
                    ChatDialogButton(title: L10n.Composer.draftNew, kind: .primary, identifier: "post-drafts-new") {
                        run("new", startNew, failure: L10n.Composer.draftOpenError, closes: true)
                    }
                    .disabled(locked || busy)
                }
            }
        }
        .accessibilityIdentifier("post-drafts-sheet")
        .task { await refresh() }
    }

    private func row(_ draft: PostDraftSummary) -> some View {
        let excerpt = draft.excerpt().isEmpty ? L10n.Composer.draftUntitled : draft.excerpt()
        let isOpen = draft.id == current
        let details = [
            draft.updatedAt > 0 ? L10nFormat.relative(draft.updated) : "",
            draft.media > 0 ? L10n.Composer.draftMedia(count: draft.media) : "",
            draft.audio ? L10n.Composer.draftAudio : "",
            draft.poll ? L10n.Composer.draftPoll : "",
        ].filter { !$0.isEmpty }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 6) {
            Text(excerpt).font(.lexend(15, .semibold)).foregroundStyle(theme.ink).lineLimit(2)
            if !details.isEmpty { Text(details).font(.lexend(13)).foregroundStyle(theme.muted) }
            HStack(spacing: 8) {
                if confirm == draft.id {
                    ChatDialogButton(title: L10n.Common.cancel, identifier: "post-draft-cancel") { confirm = "" }
                        .disabled(locked)
                    ChatDialogButton(title: L10n.Composer.draftDeleteConfirm, identifier: "post-draft-delete-confirm") {
                        run(draft.id, { try await delete(draft.id) }, failure: L10n.Composer.draftDeleteError)
                    }
                    .disabled(locked)
                } else {
                    if isOpen {
                        Text(L10n.Composer.draftCurrent).font(.lexend(14, .semibold)).foregroundStyle(theme.accent)
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("post-draft-current")
                    } else {
                        ChatDialogButton(title: L10n.Composer.draftOpen, identifier: "post-draft-open") {
                            run(draft.id, { try await open(draft.id) }, failure: L10n.Composer.draftOpenError, closes: true)
                        }
                        .disabled(locked || busy)
                    }
                    ChatDialogButton(title: L10n.Composer.draftDelete, identifier: "post-draft-delete") { confirm = draft.id }
                        .disabled(locked)
                        .accessibilityLabel(L10n.Composer.draftDeleteA11y(excerpt: excerpt))
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 14).fill(isOpen ? theme.accentSoft.opacity(0.35) : theme.surface))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(theme.line, lineWidth: 1))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("post-draft-row")
    }

    private func refresh() async {
        do {
            drafts = try await load()
            error = ""
        } catch {
            self.error = L10n.Composer.draftsError
        }
    }

    private func run(_ id: String, _ action: @escaping () async throws -> Void, failure: String, closes: Bool = false) {
        guard !locked else { return }
        working = id
        error = ""
        Task { @MainActor in
            defer {
                working = ""
                confirm = ""
            }
            do {
                try await action()
                if closes { close() } else { await refresh() }
            } catch {
                self.error = failure
            }
        }
    }
}
