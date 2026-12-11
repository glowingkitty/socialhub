// Edit one's own post (docs/specs/posting.md "Editing"): the text and the place, with the
// composer's shared place picker; photos and videos stay. A public edit is checked before anyone
// sees it: "Checking…", then either saved (the card shows "· edited"), or blocked (the previous
// version stays, with the statement of reasons and its Appeal) or held for review. Wording: Kit
// `EditCopy`; actions: AppModel+Moderation.swift `editPost`.
//
// Web counterparts: frontend/src/lib/components/PostEditDialog.tsx, PostEditDialog.css,
// ReportDialog.css (the dialog card), frontend/src/lib/components/PlacePicker.tsx
import SwiftUI
import SocialHubKit

struct PostEditSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let post: Post
    let close: () -> Void
    /// Previews: start with this outcome shown.
    var initial: EditResult? = nil

    @State private var text = ""
    @State private var location: PostLocation?
    @State private var picking = false
    @State private var place: MeetingPlace?
    @State private var saving = false
    @State private var outcome: EditResult?
    @State private var error = ""
    @State private var loaded = false
    @State private var naming = 0

    private var isPublic: Bool { post.audience == "public" }
    private var canSave: Bool { EditCopy.canSave(text: text, location: location, post: post, saving: saving) }

    var body: some View {
        PostDialogCard(label: EditCopy.title, identifier: "post-edit-dialog", close: { if !saving { close() } }) {
            PostDialogTitle(text: EditCopy.title)
            VStack(alignment: .leading, spacing: 12) {
                TextField("", text: $text, axis: .vertical)
                    .font(.lexend(16))
                    .foregroundStyle(theme.ink)
                    .lineLimit(4...12)
                    .frame(minHeight: 120, alignment: .topLeading)
                    .padding(10)
                    .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.surfaceSoft))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .strokeBorder(PostTextLimit.isOver(text) ? Color.hex(0xc62f2f) : theme.line, lineWidth: 1))
                    .disabled(saving)
                    .accessibilityLabel(EditCopy.textLabel)
                    .accessibilityIdentifier("post-edit-text")
                    .onChange(of: text) { _, _ in if loaded { outcome = nil } }
                if let count = EditCopy.count(text) {
                    Text(count).font(.lexend(13)).foregroundStyle(theme.muted)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .accessibilityIdentifier("post-edit-count")
                }
                placeRow
                if picking {
                    PlacePicker(value: Binding(get: { place }, set: { _ in }),
                                fallback: post.location?.point,
                                gatherings: PrivateProfile.gatheringPlaces(events: model.state.events, spaces: model.state.spaces, fixtures: model.fixtures),
                                purpose: .post,
                                onChoose: choose)
                }
                Text(EditCopy.disclosure(public: isPublic))
                    .font(.lexend(13.6)).foregroundStyle(theme.muted).lineSpacing(4)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("post-edit-disclosure")
                if saving && isPublic {
                    Text(EditCopy.checking).font(.lexend(14)).foregroundStyle(theme.ink)
                        .accessibilityIdentifier("post-edit-checking")
                }
                if let outcome, !outcome.applied { outcomeView(outcome) }
                if !error.isEmpty {
                    Text(error).font(.lexend(14.4)).foregroundStyle(Color.hex(0xc62f2f))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("post-edit-error")
                }
            }
        } actions: {
            ChatDialogButton(title: EditCopy.cancel, identifier: "post-edit-cancel", action: close)
                .disabled(saving)
            ChatDialogButton(title: saving ? (isPublic ? EditCopy.checking : EditCopy.saving) : EditCopy.save, kind: .primary,
                             identifier: "post-edit-save") { save() }
                .disabled(!canSave)
                .opacity(canSave ? 1 : 0.5)
        }
        .onAppear {
            guard !loaded else { return }
            text = post.text
            location = post.location
            outcome = initial
            DispatchQueue.main.async { loaded = true }
        }
    }

    private var placeRow: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(location?.label ?? EditCopy.noPlace)
                .font(.lexend(14.4, .semibold))
                .foregroundStyle(location == nil ? theme.muted : theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("post-edit-place-label")
            HStack(spacing: 8) {
                ChatDialogButton(title: location == nil ? EditCopy.addPlace : EditCopy.changePlace, identifier: "post-edit-place") {
                    picking.toggle()
                }
                .disabled(saving)
                .accessibilityValue(picking ? L10n.Posts.a11yExpanded : L10n.Posts.a11yCollapsed)
                if location != nil {
                    ChatDialogButton(title: EditCopy.removePlace, identifier: "post-edit-remove-place") {
                        location = nil
                        place = nil
                        picking = false
                        naming += 1
                    }
                    .disabled(saving)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(EditCopy.placeGroup)
    }

    @ViewBuilder private func outcomeView(_ outcome: EditResult) -> some View {
        if outcome.held {
            Text(EditCopy.held).font(.lexend(14)).foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("post-edit-held")
        } else if let statement = outcome.statement {
            StatementOfReasonsView(statement: statement, noun: .edit, onAppeal: { try await model.appealPost(post.id) },
                                   identifier: "post-edit-statement")
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(theme.accentSoft))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(theme.accent, lineWidth: 1))
        } else {
            Text(EditCopy.notPublished).font(.lexend(14.4)).foregroundStyle(Color.hex(0xc62f2f))
                .accessibilityIdentifier("post-edit-error")
        }
    }

    /// A venue or search result is used exactly with its name; your own spot or a pin set on the
    /// map is named on this device first (web `choose`).
    private func choose(_ next: MeetingPlace?) {
        place = next
        naming += 1
        let request = naming
        switch PostPlacePick.pick(next) {
        case .none: break
        case .exact(let exact): if let exact { location = exact }
        case .nameOnDevice(let spot):
            Task { @MainActor in
                let name = await PostSpotNamer.name(spot)
                guard request == naming, let current = place else { return }
                if let exact = PostPlacePick.exactLocation(current, label: name) { location = exact }
            }
        }
    }

    private func save() {
        guard canSave else { return }
        saving = true
        error = ""
        outcome = nil
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let newText: String? = trimmed != post.text ? trimmed : nil
        let newLocation: PostLocation?? = location != post.location ? .some(location) : nil
        Task { @MainActor in
            do {
                let result = try await model.editPost(post.id, text: newText, location: newLocation)
                saving = false
                if result.applied { close() } else { outcome = result }
            } catch {
                saving = false
                self.error = EditCopy.failure(error)
            }
        }
    }
}
