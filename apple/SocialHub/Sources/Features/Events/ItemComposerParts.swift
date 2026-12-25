// Shared parts of the event and project composers: the dialog card above the shell (dimmed,
// blurred backdrop, 25pt card, round × close), labelled text fields and boxes, radio and check
// rows, the hint/status/error lines, the footer, and the media field (photos and videos chosen
// with the system picker and prepared on this device exactly like post media: three sizes,
// video transcode, background upload on the live core).
//
// Web counterparts: frontend/src/lib/components/ItemComposer.css, ItemMediaField.tsx,
// frontend/src/lib/Modal.tsx, frontend/src/lib/styles.css (.modal, label, input, .button)
import PhotosUI
import SwiftUI
import SocialHubKit

struct ItemComposerCard<Content: View>: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let label: String
    let identifier: String
    let close: () -> Void
    var bottomSheet = false
    var sheetWidth: CGFloat = 620
    @ViewBuilder let content: () -> Content
    @State private var shown = false

    var body: some View {
        Group {
            if bottomSheet {
                BottomSheet(maxWidth: sheetWidth, close: close) {
                    fields
                }
            } else {
                ZStack {
                    OverlayBackdrop(tint: Color.hex(0x17231f, alpha: 0x66), close: close)
                    fields
                        .frame(maxWidth: 560)
                        .padding(14)
                        .opacity(shown ? 1 : 0)
                        .offset(y: shown || reduced ? 0 : 8)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
        .onAppear {
            withAnimation(reduced ? nil : .timingCurve(0.215, 0.61, 0.355, 1, duration: 0.14)) { shown = true }
        }
        .holdsSectionModal()
    }

    private var fields: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) { content() }
                .padding(.horizontal, 24).padding(.top, 26).padding(.bottom, 24)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 25, style: .continuous).fill(theme.page))
                .overlay(RoundedRectangle(cornerRadius: 25, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                .overlay(alignment: .topTrailing) {
                    Button(action: close) {
                        Text("×").font(.lexend(20.8)).foregroundStyle(theme.ink)
                            .frame(width: 34, height: 34)
                            .background(Circle().fill(theme.surfaceSoft))
                    }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(L10n.Common.close)
                    .accessibilityIdentifier("item-composer-close")
                    .padding(.top, 12).padding(.trailing, 13)
                }
                .shadow(color: .black.opacity(0.2), radius: 40, x: 0, y: 25)
        }
        .accessibilityIdentifier("item-composer-scroll")
        .defaultScrollAnchor(bottomSheet ? .bottom : .top, for: .alignment)
        .scrollBounceBehavior(.basedOnSize)
        .scrollDismissesKeyboard(.immediately)
    }
}

struct ItemHeading: View {
    @Environment(\.theme) private var theme
    let text: String
    var body: some View {
        Text(text).font(.lexend(20, .bold)).foregroundStyle(theme.ink)
            .padding(.trailing, 36)
            .accessibilityAddTraits(.isHeader)
    }
}

/// A labelled input box (web `label` + `input`).
struct ItemField<Input: View>: View {
    @Environment(\.theme) private var theme
    let label: String
    var identifier: String
    @ViewBuilder let input: () -> Input

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            Text(label).font(.lexend(14.4)).foregroundStyle(theme.ink)
            input()
                .font(.lexend(16))
                .foregroundStyle(theme.ink)
                .padding(.horizontal, 12).padding(.vertical, 10)
                .frame(minHeight: 46, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.page))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                .accessibilityLabel(label)
                .accessibilityIdentifier(identifier)
        }
    }
}

struct ItemTextField: View {
    @FocusState private var focused: Bool
    let label: String
    let identifier: String
    @Binding var text: String
    var limit = 200
    var multiline = false
    var url = false

    var body: some View {
        ItemField(label: label, identifier: identifier) {
            Group {
                if multiline {
                    TextField("", text: $text, axis: .vertical).lineLimit(3...8)
                } else {
                    TextField("", text: $text, prompt: url ? Text("https://") : nil)
                }
            }
            .focused($focused)
            .onSubmit { focused = false }
            #if os(iOS)
            .keyboardType(url ? .URL : .default)
            .textInputAutocapitalization(url ? .never : .sentences)
            #endif
            .autocorrectionDisabled(url)
            .onChange(of: text) { _, value in if value.count > limit { text = String(value.prefix(limit)) } }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(TapGesture().onEnded { focused = true })
    }
}

/// A fieldset legend.
struct ItemLegend: View {
    @Environment(\.theme) private var theme
    let text: String
    var body: some View {
        Text(text).font(.lexend(15.2, .semibold)).foregroundStyle(theme.ink).accessibilityAddTraits(.isHeader)
    }
}

struct ItemHint: View {
    @Environment(\.theme) private var theme
    let text: String
    var identifier: String? = nil
    var body: some View {
        Text(text).font(.lexend(12.8)).foregroundStyle(theme.muted)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier(identifier ?? "item-hint")
    }
}

/// One radio option: a ring with a dot, the bold label and an optional hint underneath.
struct ItemRadio: View {
    @Environment(\.theme) private var theme
    let label: String
    var hint: String? = nil
    /// Who-can-see choices: the audience icon before the label (web AudienceIcon, 16pt).
    var audience: AudienceKind? = nil
    let selected: Bool
    var enabled = true
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: 10) {
                Circle().strokeBorder(selected ? theme.accent : theme.line, lineWidth: 2)
                    .overlay(Circle().fill(selected ? theme.accent : .clear).padding(5))
                    .frame(width: 20, height: 20)
                    .padding(.top, 1)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 5) {
                        if let audience { AudienceIconView(kind: audience, size: 16) }
                        Text(label).font(.lexend(15.2, hint == nil ? .regular : .bold))
                    }
                    .foregroundStyle(theme.ink)
                    if let hint { Text(hint).font(.lexend(12.8)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
        .audienceGlyphHook(audience)
        .accessibilityIdentifier(identifier)
    }
}

/// A checkbox row (web `.item-check`).
struct ItemCheck: View {
    @Environment(\.theme) private var theme
    let label: String
    let checked: Bool
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 5, style: .continuous)
                    .strokeBorder(checked ? theme.accent : theme.line, lineWidth: 2)
                    .background(RoundedRectangle(cornerRadius: 5, style: .continuous).fill(checked ? theme.accent : .clear))
                    .overlay(Text(checked ? "✓" : "").font(.lexend(13, .bold)).foregroundStyle(theme.inverse))
                    .frame(width: 20, height: 20)
                Text(label).font(.lexend(15.2)).foregroundStyle(theme.ink).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(label)
        .accessibilityValue(checked ? "checked" : "unchecked")
        .accessibilityAddTraits(checked ? [.isSelected, .isButton] : .isButton)
        .accessibilityIdentifier(identifier)
    }
}

/// A pill button: primary (filled), outline, plain or danger outline (web `.button`).
struct ItemButton: View {
    @Environment(\.theme) private var theme
    enum Kind { case primary, outline, plain, danger }
    let title: String
    var kind: Kind = .outline
    var identifier: String
    var upload = false
    var fill = false
    /// An asset image before the title (the Navigate choices' map app icons).
    var icon: String? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if upload { UploadGlyph() }
                if let icon {
                    Image(icon).resizable().scaledToFit().frame(width: 18, height: 18).accessibilityHidden(true)
                }
                Text(title)
            }
                .font(.lexend(14.4, .medium))
                .foregroundStyle(foreground)
                .padding(.horizontal, 16)
                .frame(maxWidth: fill ? .infinity : nil, minHeight: 44)
                .background(Capsule().fill(kind == .primary ? theme.accent : kind == .plain ? theme.surfaceSoft : theme.page))
                .overlay(Capsule().strokeBorder(kind == .outline || kind == .danger ? border : .clear, lineWidth: 1))
        }
        .buttonStyle(.pressable)
        .accessibilityIdentifier(identifier)
    }

    private var foreground: Color {
        switch kind {
        case .primary: theme.inverse
        case .danger: Color.hex(0xc62f2f)
        default: theme.accent
        }
    }
    private var border: Color { kind == .danger ? Color.hex(0xc62f2f) : theme.accent }
}

struct ItemError: View {
    let text: String
    var body: some View {
        Text(text).font(.lexend(14.4)).foregroundStyle(Color.hex(0xc62f2f))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.updatesFrequently)
            .accessibilityIdentifier("item-error")
    }
}

// MARK: Media field

/// One entry of the media field: an item already saved (kept by index) or a new prepared file.
enum ItemMediaEntry: Identifiable, Equatable {
    case kept(index: Int, attachment: PostAttachment?, video: Bool)
    case new(PreparedPostMedia)
    var id: String {
        switch self {
        case .kept(let index, _, _): "keep-\(index)"
        case .new(let media): media.id
        }
    }
    var ref: ItemMediaRef {
        switch self {
        case .kept(let index, _, _): .keep(index)
        case .new(let media): .new(media)
        }
    }
    var isVideo: Bool {
        switch self {
        case .kept(_, _, let video): video
        case .new(let media): media.isVideo
        }
    }
}

/// Photos and videos for an event cover (max 1) or a project (max 10), prepared like post media.
struct ItemMediaField: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let label: String
    let max: Int
    @Binding var entries: [ItemMediaEntry]
    @Binding var busy: Bool
    /// On the picture of a refined sheet: one dark pill, or the buttons for the chosen cover.
    var onPicture = false
    private struct Editing: Identifiable {
        let media: PreparedPostMedia
        let origin: PhotoEditOrigin
        var id: String { media.id }
    }
    @State private var editing: Editing?
    @State private var originals: [String: PhotoEditOrigin] = [:]
    @State private var picking = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var preparing = 0
    @State private var error = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if onPicture {
                cover
            } else if !entries.isEmpty || preparing > 0 {
                ScrollView(.horizontal) {
                    HStack(spacing: 10) {
                        ForEach(entries) { entry in tile(entry) }
                        ForEach(0..<preparing, id: \.self) { _ in
                            RoundedRectangle(cornerRadius: 12).fill(theme.surfaceSoft)
                                .frame(width: 96, height: 96)
                                .overlay(ProgressView())
                                .accessibilityLabel(L10n.Chats.preparing)
                        }
                    }
                }
                .scrollIndicators(.hidden)
            }
            if !onPicture, entries.count + preparing < max {
                ItemButton(title: label, kind: .outline, identifier: "item-media-add", upload: true) { pick() }
            }
            if !error.isEmpty {
                if onPicture { CoverPill(title: error) } else { ItemError(text: error) }
            }
        }
        .coverPresentation(item: $editing) { target in
            PhotoEditorView(source: target.origin.source, initial: target.origin.edit, initialTool: .draw,
                            onCancel: { editing = nil }) { edit in
                editing = nil
                apply(target, edit: edit)
            }
        }
        .photosPicker(isPresented: $picking, selection: $picked, maxSelectionCount: Swift.max(1, room),
                      matching: .any(of: [.images, .videos]), preferredItemEncoding: .current)
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            picked = []
            attach(items.map { .picker($0) })
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("item-media")
    }

    @ViewBuilder private var cover: some View {
        if preparing > 0 {
            CoverPill(title: L10n.Chats.preparing)
        } else if let entry = entries.first {
            HStack(spacing: 8) {
                if case .new(let media) = entry, !media.isVideo {
                    CoverButton(icon: .pencil, label: L10n.Composer.photoEditTitle, identifier: "item-media-edit") { openEditor(media) }
                        .disabled(busy)
                }
                CoverButton(icon: .x, label: entry.isVideo ? L10n.Composer.a11yRemoveVideo : L10n.AddContact.removePhoto,
                            identifier: "item-media-remove") { remove(entry) }
            }
        } else {
            Button { pick() } label: { CoverPill(icon: .camera, title: label) }
                .buttonStyle(.pressableFlat)
                .accessibilityIdentifier("item-media-add")
        }
    }

    private func tile(_ entry: ItemMediaEntry) -> some View {
        ZStack(alignment: .topTrailing) {
            Group {
                switch entry {
                case .new(let media):
                    DraftMediaThumb(url: model.postDraft.files.url(media, .thumb))
                case .kept(_, let attachment, _):
                    if let attachment { LocalPostImage(attachment: attachment, thumbnail: true) } else { theme.surfaceSoft }
                }
            }
            .frame(width: 96, height: 96)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            Button { remove(entry) } label: {
                Text("×").font(.lexend(16, .bold)).foregroundStyle(.white)
                    .frame(width: 28, height: 28).background(Circle().fill(.black.opacity(0.6)))
            }
            .buttonStyle(.pressable)
            .padding(4)
            .accessibilityLabel(entry.isVideo ? L10n.Composer.a11yRemoveVideo : L10n.AddContact.removePhoto)
            .accessibilityIdentifier("item-media-remove")
            if case .new(let media) = entry, !media.isVideo {
                Button { openEditor(media) } label: {
                    Image(systemName: "pencil").font(.system(size: 16)).foregroundStyle(.white)
                        .frame(width: 28, height: 28).background(Circle().fill(.black.opacity(0.7)))
                }
                .buttonStyle(.pressable)
                .padding(4)
                .frame(maxWidth: 96, maxHeight: 96, alignment: .bottomLeading)
                .disabled(busy)
                .accessibilityLabel(L10n.Composer.photoEditTitle)
                .accessibilityIdentifier("item-media-edit")
            }
        }
        .accessibilityIdentifier("item-media-tile")
    }

    private func openEditor(_ media: PreparedPostMedia) {
        do {
            let origin: PhotoEditOrigin
            if let stored = originals[media.id] { origin = stored }
            else { origin = try PhotoEditOrigin(source: model.postDraft.files.data(media, .full), kept: false) }
            editing = Editing(media: media, origin: origin)
        } catch { self.error = L10n.Chats.photoEditorError }
    }

    private func apply(_ target: Editing, edit: PhotoEdit?) {
        guard target.origin.needsWork(edit) else { return }
        let files = model.postDraft.files
        let id = UUID().uuidString
        error = ""
        busy = true
        preparing += 1
        Task {
            defer { preparing -= 1; busy = preparing > 0 }
            do {
                var item = try await Task.detached {
                    try PhotoEditRenderer.prepare(target.origin.source, edit: edit, id: id, files: files)
                }.value
                guard let position = entries.firstIndex(where: { $0.id == target.id }) else {
                    files.remove(id)
                    return
                }
                if case .new(let previous) = entries[position] { item.aiProvenance = previous.aiProvenance }
                originals[target.id] = nil
                originals[id] = PhotoEditOrigin(source: target.origin.source, edit: edit, kept: target.origin.kept)
                model.liveItems?.uploads.discard(target.id)
                files.remove(target.id)
                entries[position] = .new(item)
                model.liveItems?.uploads.add(item)
            } catch {
                files.remove(id)
                self.error = L10n.Chats.photoEditsError
            }
        }
    }

    private func pick() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-SHUITest"), args.contains("-SHTestPostPhoto") { attach([.testPhoto]) }
        else if args.contains("-SHUITest"), args.contains("-SHTestPostVideo") { attach([.testVideo]) }
        else { picking = true }
    }

    /// Free slots, never negative (`prefix` traps on a negative count, e.g. when an edited
    /// item already holds more media than the limit or picks are still preparing).
    private var room: Int { Swift.max(0, max - entries.count - preparing) }

    private func attach(_ sources: [PostAttachSource]) {
        error = ""
        let files = model.postDraft.files
        let live = model.liveItems
        let chosen = Array(sources.prefix(room))
        preparing += chosen.count
        busy = true
        Task {
            for source in chosen {
                let id = UUID().uuidString
                do {
                    let (item, original, _, _) = try await Task.detached {
                        try await PostComposerModel.processKeepingOriginal(source, id: id, files: files) { _ in }
                    }.value
                    if let original { originals[id] = PhotoEditOrigin(source: original) }
                    entries.append(.new(item))
                    live?.uploads.add(item)
                } catch {
                    files.remove(id)
                    self.error = (error as? LocalizedError)?.errorDescription ?? PostMediaError.unreadableImage.localizedDescription
                }
                preparing -= 1
            }
            busy = preparing > 0
        }
    }

    private func remove(_ entry: ItemMediaEntry) {
        if case .new(let media) = entry {
            originals[media.id] = nil
            model.liveItems?.uploads.discard(media.id)
            model.postDraft.remove([media.id])
        }
        entries.removeAll { $0.id == entry.id }
    }
}

/// White on a dark ground, readable on every picture.
struct CoverPill: View {
    var icon: LucideIcon? = nil
    let title: String

    var body: some View {
        HStack(spacing: 8) {
            if let icon { RefinedIcon(icon, size: 20) }
            Text(title).font(RefinedText.value).multilineTextAlignment(.leading)
        }
        .foregroundStyle(.white)
        .padding(.leading, 13)
        .padding(.trailing, 16)
        .padding(.vertical, 6)
        .frame(minHeight: 44)
        .background(Color.rgba(0x100e0e9e), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
    }
}

private struct CoverButton: View {
    let icon: LucideIcon
    let label: String
    let identifier: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            RefinedIcon(icon, size: 20)
                .foregroundStyle(.white)
                .frame(width: 44, height: 44)
                .background(Color.rgba(0x100e0e9e), in: Circle())
        }
        .buttonStyle(.pressableFlat)
        .refinedTooltip(label)
        .accessibilityLabel(label)
        .accessibilityIdentifier(identifier)
    }
}
