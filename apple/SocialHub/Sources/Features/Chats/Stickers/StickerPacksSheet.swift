// Manage sticker packs (docs/specs/stickers.md): the list (your packs with ↑/↓ reorder, the
// built-in packs), New pack, Import from Telegram (link, Find pack, Add to my stickers, progress,
// failed items, Open pack) and a pack's page (rename, Telegram attribution and link sharing, Add
// stickers from Photos or Files, emoji per sticker, remove, Delete pack with confirmation).
// Guests see the guest notice and only the built-in packs. Custom SocialHub dialog chrome like
// the group dialogs; the photo picker and file importer are the system's.
//
// Web counterparts: frontend/src/lib/components/StickerPacksDialog.tsx (+ .css),
// frontend/src/lib/sticker-library.ts (errors, addImages, importTelegramPack)
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers
import SocialHubKit

struct StickerPacksSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let close: () -> Void
    /// Show this pack in the picker.
    var onOpenPack: ((String) -> Void)?
    /// Start on the Telegram import with this link ("Add this pack" on a received sticker).
    var importLink: String?

    enum Page: Equatable { case list, pack(String), create, importing(String) }
    @State private var page: Page = .list

    private var library: StickerLibraryModel { model.stickerLibrary }

    private var title: String {
        switch page {
        case .list: L10n.Stickers.packsTitle
        case .pack(let id): library.pack(id)?.title ?? L10n.Stickers.packFallback
        case .create: L10n.Stickers.newPackTitle
        case .importing: L10n.Stickers.importFromTelegram
        }
    }

    var body: some View {
        ZStack {
            theme.scrim.ignoresSafeArea().onTapGesture(perform: close).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 0) {
                header.padding(.bottom, 16)
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) { content }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.bottom, 4)
                }
                .scrollIndicators(.hidden)
                .scrollDismissesKeyboard(.interactively)
            }
            .padding(20)
            .frame(maxWidth: 520, maxHeight: 720)
            .background(RoundedRectangle(cornerRadius: 24, style: .continuous).fill(theme.page))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
            .shadow(color: theme.shadow, radius: 9, x: 0, y: 5)
            .padding(.horizontal, 16)
            .padding(.vertical, 40)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(title)
            .accessibilityIdentifier("sticker-packs")
        }
        .onAppear {
            if let importLink { page = .importing(importLink) }
        }
        .task { await library.refresh() }
    }

    private var header: some View {
        HStack(spacing: 8) {
            if page != .list {
                Button { page = .list } label: { circle("‹") }
                    .buttonStyle(.pressable)
                    .accessibilityLabel(L10n.Stickers.a11yBackToPacks)
                    .accessibilityIdentifier("sticker-packs-back")
            }
            Text(title).font(.lexend(19.2, .bold)).foregroundStyle(theme.ink).lineLimit(1)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("sticker-packs-title")
            Spacer(minLength: 0)
            Button(action: close) { circle("×") }
                .buttonStyle(.pressable)
                .accessibilityLabel(L10n.Common.close)
                .accessibilityIdentifier("sticker-packs-close")
        }
    }

    private func circle(_ glyph: String) -> some View {
        Text(glyph).font(.lexend(24)).foregroundStyle(theme.ink)
            .frame(width: 36, height: 36)
            .background(Circle().fill(theme.surfaceSoft))
    }

    @ViewBuilder
    private var content: some View {
        if !library.canEdit, page != .list {
            StickerGuestNotice(before: close)
        } else {
            switch page {
            case .list:
                StickerPackList(open: { page = .pack($0) }, create: { page = .create }, importPack: { page = .importing("") }, close: close)
            case .create:
                StickerCreatePack(created: { page = .pack($0) })
            case .importing(let link):
                StickerImportPack(initial: link, done: { page = .pack($0) })
            case .pack(let id):
                if let pack = library.pack(id) {
                    StickerPackDetail(pack: pack, deleted: { page = .list }, use: onOpenPack.map { open in { open(pack.id) } })
                } else {
                    StickerNote(text: L10n.Stickers.packDeleted)
                }
            }
        }
    }
}

// MARK: - Shared pieces

struct StickerGuestNotice: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    /// Runs before the account sheet opens (closes Manage packs, which covers the app).
    var before: () -> Void = {}
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(Stickers.guestNotice).font(.lexend(13.6)).foregroundStyle(theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                before()
                model.guest.signupTab = "Sign up" // i18n-ignore: tab id
                model.guest.signupOpen = true
            } label: {
                StickerButtonLabel(title: L10n.Stickers.createAccount, primary: true)
            }
            .buttonStyle(.pressable)
            .accessibilityIdentifier("sticker-guest-signup")
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sticker-guest-notice")
    }
}

struct StickerButtonLabel: View {
    @Environment(\.theme) private var theme
    let title: String
    var primary = false
    var danger = false
    var body: some View {
        Text(title).font(.lexend(14.4, .medium))
            .foregroundStyle(primary || danger ? theme.inverse : theme.ink)
            .padding(.horizontal, 18).frame(minHeight: 42)
            .background(Capsule().fill(danger ? Color.hex(0xa52a2a) : primary ? theme.accent : theme.page))
            .overlay(Capsule().strokeBorder(primary || danger ? Color.clear : theme.line, lineWidth: 1))
    }
}

struct StickerNote: View {
    @Environment(\.theme) private var theme
    let text: String
    var body: some View {
        Text(text).font(.lexend(12.8)).foregroundStyle(theme.muted).fixedSize(horizontal: false, vertical: true)
    }
}

struct StickerErrorText: View {
    let text: String
    var body: some View {
        Text(text).font(.lexend(13.6)).foregroundStyle(Color.hex(0xa52a2a))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("sticker-packs-error")
    }
}

struct StickerField: View {
    @Environment(\.theme) private var theme
    let label: String
    @Binding var text: String
    var prompt = ""
    var identifier: String
    var url = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.lexend(12)).foregroundStyle(theme.ink)
            TextField("", text: $text, prompt: Text(prompt).foregroundStyle(theme.muted))
                .font(.lexend(16))
                #if os(iOS)
                .textInputAutocapitalization(url ? .never : .sentences)
                .keyboardType(url ? .URL : .default)
                #endif
                .autocorrectionDisabled(url)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.page))
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
                .onChange(of: text) { _, value in if value.count > 64 && !url { text = String(value.prefix(64)) } }
                .accessibilityLabel(label)
                .accessibilityIdentifier(identifier)
        }
    }
}

struct StickerSectionHeading: View {
    @Environment(\.theme) private var theme
    let text: String
    var body: some View {
        Text(text).font(.lexend(13.6, .semibold)).foregroundStyle(theme.muted).accessibilityAddTraits(.isHeader)
    }
}

/// "Importing 3 of 12…", the bar and the items that couldn't be added (web ProgressView).
struct StickerProgressView: View {
    @Environment(\.theme) private var theme
    let progress: StickerProgress
    let verb: String
    @State private var showFailed = false
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(progress.status(verb)).font(.lexend(13.6)).foregroundStyle(theme.ink)
                .accessibilityIdentifier("sticker-progress-status")
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(theme.surfaceStrong)
                    Capsule().fill(theme.accent)
                        .frame(width: geo.size.width * CGFloat(progress.done) / CGFloat(max(progress.total, 1)))
                }
            }
            .frame(height: 6)
            .accessibilityElement()
            .accessibilityLabel(verb == "imported" ? L10n.Stickers.a11yProgressImported : L10n.Stickers.a11yProgressAdded)
            .accessibilityValue(L10n.Stickers.a11yProgressValue(done: progress.done, total: progress.total))
            if !progress.failed.isEmpty {
                Button { showFailed.toggle() } label: {
                    Text((showFailed || progress.finished ? "▾ " : "▸ ") + L10n.Stickers.failedCount(count: progress.failed.count))
                        .font(.lexend(13.6, .medium)).foregroundStyle(theme.ink)
                }
                .buttonStyle(.pressableFlat)
                .accessibilityIdentifier("sticker-progress-failed")
                if showFailed || progress.finished {
                    VStack(alignment: .leading, spacing: 4) {
                        ForEach(Array(progress.failed.enumerated()), id: \.offset) { _, item in
                            Text(L10n.Stickers.failedLine(label: item.label, reason: item.reason)).font(.lexend(12.8)).foregroundStyle(theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("sticker-progress-failures")
                }
            }
        }
    }
}

// MARK: - List

private struct StickerPackList: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let open: (String) -> Void
    let create: () -> Void
    let importPack: () -> Void
    let close: () -> Void
    @State private var busy = false
    @State private var failure: String?

    private var library: StickerLibraryModel { model.stickerLibrary }

    var body: some View {
        if library.canEdit {
            HStack(spacing: 8) {
                Button(action: create) { StickerButtonLabel(title: L10n.Stickers.newPack, primary: true) }
                    .buttonStyle(.pressable).accessibilityIdentifier("sticker-new-pack")
                Button(action: importPack) { StickerButtonLabel(title: L10n.Stickers.importFromTelegram) }
                    .buttonStyle(.pressable).accessibilityIdentifier("sticker-import-telegram")
            }
        } else {
            StickerGuestNotice(before: close)
        }
        if let text = failure ?? library.error { StickerErrorText(text: text) }
        if library.canEdit {
            StickerSectionHeading(text: L10n.Stickers.yourPacks)
            if library.packs.isEmpty {
                StickerNote(text: Stickers.emptyList).accessibilityIdentifier("sticker-packs-empty")
            } else {
                VStack(spacing: 8) {
                    ForEach(Array(library.packs.enumerated()), id: \.element.id) { index, pack in row(pack, index: index) }
                }
            }
        }
        StickerSectionHeading(text: L10n.Stickers.builtin)
        VStack(spacing: 8) {
            ForEach(model.fixtures.stickerPacks) { pack in
                HStack(spacing: 12) {
                    WebPhoto(path: pack.stickers.first?.src, contentMode: .fit).frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(StickerCatalog.title(pack)).font(.lexend(13.6, .bold)).foregroundStyle(theme.ink)
                        Text(L10n.Stickers.builtinCount(count: pack.stickers.count)).font(.lexend(11.2)).foregroundStyle(theme.muted)
                    }
                    Spacer(minLength: 0)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("sticker-builtin-\(pack.id)")
            }
        }
    }

    private func row(_ pack: OwnPack, index: Int) -> some View {
        HStack(spacing: 8) {
            Button { open(pack.id) } label: {
                HStack(spacing: 12) {
                    Group {
                        if let first = pack.stickers.first {
                            StickerView(source: library.source(first), alt: "", size: 40, animate: false)
                        } else {
                            Text("🗂️").font(.system(size: 24))
                        }
                    }
                    .frame(width: 40, height: 40)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(pack.title).font(.lexend(13.6, .bold)).foregroundStyle(theme.ink).lineLimit(1)
                        Text(Stickers.packSummary(pack)).font(.lexend(11.2)).foregroundStyle(theme.muted)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("sticker-own-pack-\(index)")
            moveButton("↑", label: L10n.Stickers.a11yMoveUp(pack: pack.title), disabled: busy || index == 0, id: "sticker-pack-up-\(index)") { move(index, by: -1) }
            moveButton("↓", label: L10n.Stickers.a11yMoveDown(pack: pack.title), disabled: busy || index == library.packs.count - 1, id: "sticker-pack-down-\(index)") { move(index, by: 1) }
        }
        .padding(10)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
    }

    private func moveButton(_ glyph: String, label: String, disabled: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(glyph).font(.lexend(16, .semibold)).foregroundStyle(theme.ink)
                .frame(width: 36, height: 36)
                .background(Circle().fill(theme.page))
                .overlay(Circle().strokeBorder(theme.line, lineWidth: 1))
        }
        .buttonStyle(.pressable)
        .disabled(disabled)
        .opacity(disabled ? 0.4 : 1)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    private func move(_ index: Int, by step: Int) {
        var ids = library.packs.map(\.id)
        let item = ids.remove(at: index)
        ids.insert(item, at: index + step)
        busy = true
        failure = nil
        Task {
            do { try await library.reorder(ids) } catch { failure = Stickers.errorText(error) }
            busy = false
        }
    }
}

// MARK: - New pack

private struct StickerCreatePack: View {
    @Environment(AppModel.self) private var model
    let created: (String) -> Void
    @State private var name = ""
    @State private var error: String?
    @State private var busy = false

    var body: some View {
        StickerField(label: L10n.Stickers.packName, text: $name, identifier: "sticker-pack-name")
            .onSubmit(submit)
        StickerNote(text: Stickers.rights)
        if let error { StickerErrorText(text: error) }
        Button(action: submit) { StickerButtonLabel(title: L10n.Stickers.createPack, primary: true) }
            .buttonStyle(.pressable)
            .disabled(busy || name.trimmingCharacters(in: .whitespaces).isEmpty)
            .accessibilityIdentifier("sticker-create-pack")
    }

    private func submit() {
        guard !busy, !name.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        busy = true
        error = nil
        Task {
            do { created(try await model.stickerLibrary.createPack(name).id) } catch { self.error = Stickers.errorText(error) }
            busy = false
        }
    }
}

// MARK: - Telegram import

private struct StickerImportPack: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let initial: String
    let done: (String) -> Void
    @State private var link = ""
    @State private var found: TelegramSet?
    @State private var progress: StickerProgress?
    @State private var packId: String?
    @State private var error: String?
    @State private var busy = false
    @State private var cancelled = false

    private var library: StickerLibraryModel { model.stickerLibrary }

    var body: some View {
        Group {
            if progress == nil {
                StickerField(label: L10n.Stickers.telegramLink, text: $link, prompt: "t.me/addstickers/name", // i18n-ignore: link format
                             identifier: "sticker-import-link", url: true)
                    .onSubmit(look)
                Button(action: look) { StickerButtonLabel(title: L10n.Stickers.findPack) }
                    .buttonStyle(.pressable)
                    .disabled(busy || link.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("sticker-find-pack")
            }
            StickerNote(text: Stickers.importNote)
            if let error { StickerErrorText(text: error) }
            if let found, progress == nil {
                VStack(alignment: .leading, spacing: 10) {
                    (Text(found.title).bold() + Text(" · " + Stickers.foundSummary(found)))
                        .font(.lexend(13.6)).foregroundStyle(theme.ink)
                        .accessibilityIdentifier("sticker-import-found")
                    Button(action: start) { StickerButtonLabel(title: L10n.Stickers.addToMyStickers, primary: true) }
                        .buttonStyle(.pressable).disabled(busy)
                        .accessibilityIdentifier("sticker-import-start")
                }
            }
            if let progress { StickerProgressView(progress: progress, verb: "imported") } // i18n-ignore: progress state identifier
            if let packId, !busy {
                Button { done(packId) } label: { StickerButtonLabel(title: L10n.Stickers.openPack, primary: true) }
                    .buttonStyle(.pressable)
                    .accessibilityIdentifier("sticker-import-open")
            }
        }
        .onAppear { if link.isEmpty { link = initial } }
        .onDisappear { cancelled = true }
    }

    private func look() {
        guard !busy, !link.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        busy = true
        error = nil
        found = nil
        Task {
            do { found = try await library.lookUp(link) } catch { self.error = Stickers.errorText(error) }
            busy = false
        }
    }

    private func start() {
        guard let found, !busy else { return }
        busy = true
        error = nil
        Task {
            do {
                let result = try await library.importTelegram(found, cancelled: { cancelled }, onProgress: { progress = $0 })
                packId = result.pack.id
            } catch {
                self.error = Stickers.errorText(error)
            }
            busy = false
        }
    }
}

// MARK: - Pack page

private struct StickerPackDetail: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.openURL) private var openURL
    let pack: OwnPack
    let deleted: () -> Void
    let use: (() -> Void)?
    @State private var name = ""
    @State private var error: String?
    @State private var busy = false
    @State private var confirm = false
    @State private var progress: StickerProgress?
    @State private var photos: [PhotosPickerItem] = []
    @State private var importing = false
    /// Shown at once; turned back if saving fails (web `share` state).
    @State private var share = false

    private var library: StickerLibraryModel { model.stickerLibrary }
    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        Group {
            HStack(alignment: .bottom, spacing: 8) {
                StickerField(label: L10n.Stickers.name, text: $name, identifier: "sticker-pack-rename-field").onSubmit(rename)
                Button(action: rename) { StickerButtonLabel(title: L10n.Stickers.rename) }
                    .buttonStyle(.pressable)
                    .disabled(busy || trimmed.isEmpty || trimmed == pack.title)
                    .accessibilityIdentifier("sticker-pack-rename")
            }
            if pack.source.isTelegram { attribution }
            if let error { StickerErrorText(text: error) }
            HStack(spacing: 8) {
                PhotosPicker(selection: $photos, maxSelectionCount: 120, matching: .images) {
                    StickerButtonLabel(title: L10n.Stickers.addStickers, primary: true)
                }
                .buttonStyle(.pressable)
                .disabled(busy)
                .accessibilityLabel(L10n.Stickers.addStickers)
                .accessibilityIdentifier("sticker-add-photos")
                Button { importing = true } label: { StickerButtonLabel(title: L10n.Stickers.fromFiles) }
                    .buttonStyle(.pressable)
                    .disabled(busy)
                    .accessibilityLabel(L10n.Stickers.a11yChooseImages)
                    .accessibilityIdentifier("sticker-add-files")
                if let use {
                    Button(action: use) { StickerButtonLabel(title: L10n.Stickers.showInPicker) }
                        .buttonStyle(.pressable)
                        .accessibilityIdentifier("sticker-show-in-picker")
                }
            }
            StickerNote(text: Stickers.addNote)
            if let progress { StickerProgressView(progress: progress, verb: "added") } // i18n-ignore: progress state identifier
            if !pack.stickers.isEmpty { grid }
            danger
        }
        .onAppear { name = pack.title; share = pack.share }
        .onChange(of: pack.title) { _, title in name = title }
        .onChange(of: pack.share) { _, value in share = value }
        .onChange(of: photos) { _, items in addPhotos(items) }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.png, .webP, .gif, .jpeg, .heic, .heif, .image],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { addFiles(urls) }
        }
    }

    private var attribution: some View {
        VStack(alignment: .leading, spacing: 8) {
            RichText(L10n.Stickers.importedFrom(title: pack.source.title ?? pack.title))
                .font(.lexend(13.6)).foregroundStyle(theme.ink).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("sticker-attribution")
            if let link = pack.source.link, let url = URL(string: link) {
                Button { openURL(url) } label: {
                    Text(Stickers.linkText(link)).font(.lexend(13.6, .medium)).foregroundStyle(theme.accent).underline()
                }
                .buttonStyle(.pressableFlat)
                .accessibilityAddTraits(.isLink)
                .accessibilityIdentifier("sticker-attribution-link")
            }
            Button(action: toggleShare) {
                HStack(alignment: .top, spacing: 10) {
                    Text(share ? "✓" : "").font(.lexend(12.8, .bold)).foregroundStyle(theme.inverse)
                        .frame(width: 22, height: 22)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(share ? theme.accent : Color.clear))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(share ? theme.accent : theme.line, lineWidth: 2))
                    Text(Stickers.shareLabel).font(.lexend(13.6)).foregroundStyle(theme.ink)
                        .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Stickers.shareLabel)
            .accessibilityValue(share ? L10n.Stickers.a11yOn : L10n.Stickers.a11yOff)
            .accessibilityAddTraits(share ? [.isSelected] : [])
            .accessibilityIdentifier("sticker-share-link")
        }
        .padding(14)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
    }

    private var grid: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96), spacing: 8)], spacing: 8) {
            ForEach(Array(pack.stickers.enumerated()), id: \.element.id) { index, sticker in
                VStack(spacing: 6) {
                    StickerView(source: library.source(sticker), alt: sticker.emoji.isEmpty ? L10n.Stickers.a11yStickerNumber(number: index + 1) : L10n.Stickers.a11yStickerNumberEmoji(number: index + 1, emoji: sticker.emoji), size: 72)
                    StickerEmojiField(sticker: sticker, index: index) { value in
                        run { try await library.setEmoji(sticker.id, value) }
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceSoft))
                .overlay(alignment: .topTrailing) {
                    Button { run { try await library.removeSticker(sticker.id) } } label: {
                        Text("×").font(.lexend(16)).foregroundStyle(theme.ink)
                            .frame(width: 28, height: 28).background(Circle().fill(theme.page))
                            .overlay(Circle().strokeBorder(theme.line, lineWidth: 1))
                    }
                    .buttonStyle(.pressable)
                    .disabled(busy)
                    .padding(4)
                    .accessibilityLabel(L10n.Stickers.a11yRemove(number: index + 1))
                    .accessibilityIdentifier("sticker-remove-\(index)")
                }
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("sticker-edit-\(index)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Stickers.a11yStickersInPack)
    }

    @ViewBuilder
    private var danger: some View {
        VStack(alignment: .leading, spacing: 10) {
            if confirm {
                Text(Stickers.deleteQuestion(pack)).font(.lexend(13.6)).foregroundStyle(theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("sticker-delete-question")
                HStack(spacing: 8) {
                    Button {
                        run { try await library.deletePack(pack.id); deleted() }
                    } label: { StickerButtonLabel(title: L10n.Stickers.deletePack, danger: true) }
                        .buttonStyle(.pressable).disabled(busy)
                        .accessibilityIdentifier("sticker-delete-confirm")
                    Button { confirm = false } label: { StickerButtonLabel(title: L10n.Stickers.keepIt) }
                        .buttonStyle(.pressable)
                        .accessibilityIdentifier("sticker-delete-keep")
                }
            } else {
                Button { confirm = true } label: { StickerButtonLabel(title: L10n.Stickers.deletePackEllipsis) }
                    .buttonStyle(.pressable)
                    .accessibilityIdentifier("sticker-delete-pack")
            }
        }
        .padding(.top, 8)
    }

    private func run(_ body: @escaping @MainActor () async throws -> Void) {
        busy = true
        error = nil
        Task {
            do { try await body() } catch { self.error = Stickers.errorText(error) }
            busy = false
        }
    }

    private func toggleShare() {
        let next = !share
        share = next
        Task {
            do { try await library.setShare(pack.id, next) } catch {
                share = !next
                self.error = Stickers.errorText(error)
            }
        }
    }

    private func rename() {
        guard !busy, !trimmed.isEmpty, trimmed != pack.title else { return }
        let value = name
        run { try await library.rename(pack.id, value) }
    }

    private func addPhotos(_ items: [PhotosPickerItem]) {
        guard !items.isEmpty else { return }
        photos = []
        let list = items.enumerated().map { index, item in
            (label: L10n.Stickers.failedImageNumber(number: index + 1), data: { @MainActor () async throws -> Data in
                guard let data = try await item.loadTransferable(type: Data.self) else { throw StickerError("unsupported_image") }
                return data
            })
        }
        add(list)
    }

    private func addFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let list = urls.map { url in
            (label: url.lastPathComponent, data: { @MainActor () async throws -> Data in
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                return try Data(contentsOf: url)
            })
        }
        add(list)
    }

    private func add(_ items: [(label: String, data: @MainActor () async throws -> Data)]) {
        run {
            _ = try await library.addImages(pack.id, items, onProgress: { progress = $0 })
        }
    }
}

/// The optional emoji of one sticker, saved when the field loses focus or on Return.
private struct StickerEmojiField: View {
    @Environment(\.theme) private var theme
    let sticker: OwnSticker
    let index: Int
    let save: (String) -> Void
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("", text: $text, prompt: Text("🙂").foregroundStyle(theme.muted))
            .font(.system(size: 16))
            .multilineTextAlignment(.center)
            .frame(width: 64, height: 32)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(theme.page))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(theme.line, lineWidth: 1))
            .focused($focused)
            .onAppear { text = sticker.emoji }
            .onChange(of: text) { _, value in if value.count > 8 { text = String(value.prefix(8)) } }
            .onChange(of: focused) { _, now in if !now { commit() } }
            .onSubmit(commit)
            .accessibilityLabel(L10n.Stickers.a11yEmojiFor(number: index + 1))
            .accessibilityIdentifier("sticker-emoji-\(index)")
    }

    private func commit() {
        let value = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if value != sticker.emoji { save(value) }
    }
}
