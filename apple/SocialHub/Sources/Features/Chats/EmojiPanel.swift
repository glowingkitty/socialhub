// Telegram-style emoji and sticker panel that takes the keyboard's place below the message
// field: Emoji (search, recently used, category jump bar that follows scrolling) and Stickers
// (the local demo packs; tapping one sends it). "Recently used" is kept on this device
// (in memory during UI tests) and refreshes each time the panel opens, never while picking.
//
// Web counterparts: frontend/src/lib/components/EmojiPanel.tsx, EmojiPanel.css,
// frontend/src/lib/emoji.ts, frontend/src/lib/stickers.ts
// Telegram-style emoji and sticker panel below the message field: Emoji (search, recently used,
// categories) and Stickers (recently used, the built-in packs, the person's own and imported packs,
// and Manage sticker packs; docs/specs/stickers.md).
//
// Web counterparts: frontend/src/lib/components/EmojiPanel.tsx (+ .css),
// frontend/src/lib/sticker-library.ts (recentStickers, rememberSticker)
import SwiftUI
import SocialHubKit

struct EmojiPanel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let onEmoji: (String) -> Void
    let onSticker: (MessageSticker) -> Void
    /// A sticker from one of the person's own or imported packs (sent with its artwork). Without
    /// it, own stickers show but can't be picked (web `onOwnSticker`).
    var onOwnSticker: ((OwnSticker, OwnPack) -> Void)? = nil

    enum Tab: String { case emoji, stickers }

    struct EmojiSection: Identifiable {
        let id: String
        let label: String
        let icon: String
        let items: [EmojiItem]
    }

    static let height: CGFloat = 280

    /// A category's name in the UI language (web `emoji.ts` labelKey); emoji names and search
    /// words stay English for now.
    static func categoryLabel(_ id: String, fallback: String) -> String {
        switch id {
        case "smileys": L10n.Emoji.categorySmileys
        case "hearts": L10n.Emoji.categoryHearts
        case "animals": L10n.Emoji.categoryAnimals
        case "food": L10n.Emoji.categoryFood
        case "activities": L10n.Emoji.categoryActivities
        case "travel": L10n.Emoji.categoryTravel
        case "objects": L10n.Emoji.categoryObjects
        default: fallback
        }
    }

    @State private var tab: Tab = .emoji
    @State private var query = ""
    @State private var recent: [String] = []
    @State private var active: String?
    @State private var packId: String?
    @State private var managing = false

    private var sections: [EmojiSection] {
        var list: [EmojiSection] = []
        let recentItems = EmojiLookup.items(for: recent, in: model.fixtures.emojiCategories)
        if !recentItems.isEmpty {
            list.append(EmojiSection(id: "recent", label: L10n.Emoji.recentlyUsed, icon: "🕘", items: recentItems))
        }
        for category in model.fixtures.emojiCategories {
            list.append(EmojiSection(id: category.id, label: Self.categoryLabel(category.id, fallback: category.label), icon: category.icon, items: category.items))
        }
        return list
    }

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 0) {
            if tab == .emoji {
                emojiBody
            } else {
                stickerBody
            }
            tabs
        }
        .frame(height: Self.height)
        .frame(maxWidth: .infinity)
        .background(theme.surfaceSoft)
        .overlay(alignment: .top) { Rectangle().fill(theme.line).frame(height: 1) }
        .onAppear {
            recent = RecentEmoji.load()
            if active == nil { active = sections.first?.id }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.Emoji.a11yPanel)
        .accessibilityIdentifier("emoji-panel")
    }

    // MARK: Emoji

    private var emojiBody: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6.4) {
                TextField("", text: $query, prompt: Text(L10n.Emoji.search).foregroundStyle(theme.muted))
                    .font(.lexend(16))
                    .foregroundStyle(theme.ink)
                    #if os(iOS)
                    .textInputAutocapitalization(.never)
                    #endif
                    .autocorrectionDisabled()
                    .padding(.horizontal, 13.6)
                    .frame(height: 40)
                    .background(Capsule().fill(theme.page))
                    .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
                    .accessibilityLabel(L10n.Emoji.search)
                    .accessibilityIdentifier("emoji-search")
                if trimmedQuery.isEmpty { categoryBar }
            }
            .padding(.top, 8.8)
            .padding(.horizontal, 9.6)
            .padding(.bottom, 3.2)

            if trimmedQuery.isEmpty {
                sectionScroll
            } else {
                searchResults
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    }

    private var categoryBar: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 3.2) {
                ForEach(sections) { section in
                    Button {
                        withAnimation(reduced ? nil : .easeInOut(duration: 0.3)) { active = section.id }
                    } label: {
                        Text(section.icon)
                            .font(.system(size: 20))
                            .frame(width: 40, height: 40)
                            .background(RoundedRectangle(cornerRadius: 12.8, style: .continuous)
                                .fill(active == section.id ? theme.surfaceStrong : Color.clear))
                    }
                    .buttonStyle(.pressableFlat)
                    .accessibilityLabel(section.label)
                    .accessibilityAddTraits(active == section.id ? [.isSelected] : [])
                    .accessibilityIdentifier("emoji-category-\(section.id)")
                }
            }
        }
        .scrollIndicators(.hidden)
    }

    private var sectionScroll: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(sections) { section in
                    VStack(alignment: .leading, spacing: 0) {
                        heading(section.label)
                        emojiGrid(section.items)
                    }
                    .id(section.id)
                }
            }
            .scrollTargetLayout()
            .padding(.horizontal, 7.2)
            .padding(.bottom, 8)
        }
        .scrollPosition(id: $active, anchor: .top)
        .scrollIndicators(.hidden)
        .accessibilityIdentifier("emoji-scroll")
    }

    @ViewBuilder
    private var searchResults: some View {
        let results = EmojiLookup.search(query, in: model.fixtures.emojiCategories)
        ScrollView {
            if results.isEmpty {
                Text(L10n.Emoji.noResults(query: trimmedQuery))
                    .font(.lexend(13.6))
                    .foregroundStyle(theme.muted)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24).padding(.horizontal, 8)
            } else {
                emojiGrid(results)
                    .padding(.horizontal, 7.2)
                    .padding(.bottom, 8)
            }
        }
        .scrollIndicators(.hidden)
        .accessibilityLabel(L10n.Emoji.a11ySearchResults)
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(.lexend(12, .semibold))
            .foregroundStyle(theme.muted)
            .padding(.top, 8.8)
            .padding(.horizontal, 3.2)
            .padding(.bottom, 4)
            .accessibilityAddTraits(.isHeader)
    }

    private func emojiGrid(_ items: [EmojiItem]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 41.6), spacing: 0)], spacing: 0) {
            ForEach(items, id: \.char) { item in
                Button {
                    pick(item)
                } label: {
                    Text(item.char)
                        .font(.system(size: 25.6))
                        .frame(maxWidth: .infinity)
                        .frame(height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.pressableFlat)
                .accessibilityLabel(item.name)
                .accessibilityIdentifier("emoji-cell")
            }
        }
    }

    private func pick(_ item: EmojiItem) {
        RecentEmoji.save(EmojiLookup.remember(item.char, in: RecentEmoji.load()))
        onEmoji(item.char)
    }

    // MARK: Stickers

    private static let recentTab = "recent"

    private var library: StickerLibraryModel { model.stickerLibrary }
    private var builtinPacks: [StickerPack] { model.fixtures.stickerPacks }
    private var recentPicks: [PickedSticker] { library.recentPicks(builtin: builtinPacks) }

    /// The selected tab: recently used first when there are any, else the first built-in pack.
    private var selected: String? {
        if let packId { return packId }
        return recentPicks.isEmpty ? builtinPacks.first?.id : Self.recentTab
    }
    private var showRecent: Bool { selected == Self.recentTab && !recentPicks.isEmpty }
    private var ownPack: OwnPack? { showRecent ? nil : library.pack(selected) }
    private var builtinPack: StickerPack? {
        if showRecent || ownPack != nil { return nil }
        return builtinPacks.first { $0.id == selected } ?? builtinPacks.first
    }
    private var picks: [PickedSticker] {
        if showRecent { return recentPicks }
        if let ownPack { return ownPack.stickers.map { .own($0, ownPack) } }
        return builtinPack?.stickers.map { .builtin($0) } ?? []
    }
    private var stickerHeading: String {
        showRecent ? L10n.Emoji.recentlyUsed : ownPack?.title ?? builtinPack.map(StickerCatalog.title) ?? ""
    }

    private var stickerBody: some View {
        VStack(spacing: 0) {
            ScrollView(.horizontal) {
                HStack(spacing: 3.2) {
                    if !recentPicks.isEmpty {
                        packButton(id: Self.recentTab, label: L10n.Emoji.a11yRecentStickers, on: showRecent) {
                            Text("🕘").font(.system(size: 20))
                        }
                    }
                    ForEach(builtinPacks) { item in
                        packButton(id: item.id, label: StickerCatalog.title(item), on: item.id == builtinPack?.id) {
                            WebPhoto(path: item.stickers.first?.src, contentMode: .fit).frame(width: 28, height: 28)
                        }
                    }
                    ForEach(library.packs) { item in
                        packButton(id: item.id, label: item.title, on: item.id == ownPack?.id) {
                            if let first = item.stickers.first {
                                StickerView(source: library.source(first), alt: "", size: 28, animate: false)
                            } else {
                                Text("🗂️").font(.system(size: 20))
                            }
                        }
                    }
                    Button { managing = true } label: {
                        Text("⚙︎").font(.system(size: 20)).foregroundStyle(theme.ink)
                            .frame(width: 40, height: 40)
                    }
                    .buttonStyle(.pressableFlat)
                    .accessibilityLabel(L10n.Emoji.a11yManagePacks)
                    .accessibilityIdentifier("sticker-packs-manage")
                }
                .padding(.top, 8.8)
                .padding(.horizontal, 9.6)
                .padding(.bottom, 3.2)
            }
            .scrollIndicators(.hidden)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(L10n.Stickers.packsTitle)

            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    heading(stickerHeading)
                    if picks.isEmpty {
                        Text(Stickers.emptyPack)
                            .font(.lexend(13.6))
                            .foregroundStyle(theme.muted)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 24).padding(.horizontal, 8)
                            .accessibilityIdentifier("sticker-pack-empty")
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 84), spacing: 4)], spacing: 4) {
                            ForEach(Array(picks.enumerated()), id: \.element.id) { index, picked in stickerCell(picked, index: index) }
                        }
                    }
                }
                .padding(.horizontal, 7.2)
                .padding(.bottom, 8)
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxHeight: .infinity, alignment: .top)
        // Packs made or imported on another device show up when the sticker tab opens.
        .task { await library.refresh() }
        .coverPresentation(isPresented: $managing) {
            StickerPacksSheet(close: { managing = false }, onOpenPack: { id in
                packId = id
                managing = false
            })
            .environment(model)
            .environment(\.theme, theme)
            .environment(\.reducedMotion, reduced)
            .presentationBackground(.clear)
        }
    }

    private func packButton<Icon: View>(id: String, label: String, on: Bool, @ViewBuilder icon: () -> Icon) -> some View {
        Button {
            packId = id
        } label: {
            icon()
                .frame(width: 40, height: 40)
                .background(RoundedRectangle(cornerRadius: 12.8, style: .continuous)
                    .fill(on ? theme.surfaceStrong : Color.clear))
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(label)
        .accessibilityAddTraits(on ? [.isSelected] : [])
        .accessibilityIdentifier("sticker-pack-\(id)")
    }

    private func stickerCell(_ picked: PickedSticker, index: Int) -> some View {
        Button {
            pickSticker(picked)
        } label: {
            Group {
                switch picked {
                case .builtin(let sticker):
                    WebPhoto(path: sticker.src, contentMode: .fit)
                case .own(let sticker, _):
                    StickerView(source: library.source(sticker), alt: "", size: 72)
                }
            }
            .frame(maxWidth: 80, maxHeight: 80)
            .padding(5.6)
            .frame(maxWidth: .infinity)
            .aspectRatio(1, contentMode: .fit)
            .contentShape(Rectangle())
        }
        .buttonStyle(.pressableFlat)
        .accessibilityLabel(L10n.Emoji.a11ySendSticker(alt: picked.alt))
        .accessibilityIdentifier(cellIdentifier(picked, index: index))
    }

    private func cellIdentifier(_ picked: PickedSticker, index: Int) -> String {
        switch picked {
        case .builtin(let sticker): "sticker-\(sticker.id.replacingOccurrences(of: "/", with: "-"))"
        case .own: "own-sticker-\(index)" // i18n-ignore: identifier
        }
    }

    private func pickSticker(_ picked: PickedSticker) {
        switch picked {
        case .builtin(let sticker):
            library.remember(picked)
            onSticker(sticker)
        case .own(let sticker, let pack):
            guard let onOwnSticker else { return }
            library.remember(picked)
            onOwnSticker(sticker, pack)
        }
    }

    private var tabs: some View {
        HStack(spacing: 5.6) {
            tabButton(.emoji, title: L10n.Emoji.tabEmoji)
            tabButton(.stickers, title: L10n.Emoji.tabStickers)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 5.6)
        .padding(.horizontal, 9.6)
        .padding(.bottom, 6.4)
        .overlay(alignment: .top) { Rectangle().fill(theme.line).frame(height: 1) }
    }

    private func tabButton(_ value: Tab, title: String) -> some View {
        let selected = tab == value
        return Button {
            tab = value
        } label: {
            Text(title)
                .font(.lexend(12.8, .semibold))
                .foregroundStyle(selected ? theme.ink : theme.muted)
                .padding(.horizontal, 16)
                .frame(minHeight: 36)
                .background(Capsule().fill(selected ? theme.surfaceStrong : Color.clear))
        }
        .buttonStyle(.pressableFlat)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
        .accessibilityIdentifier("panel-tab-\(value.rawValue)")
    }
}

/// "Recently used" emoji (newest first, at most 24): on this device, or in memory under UI tests
/// so screenshots start the same every run.
@MainActor
enum RecentEmoji {
    private static let key = "socialhub-recent-emoji"
    private static var memory: [String] = []
    private static var inMemory: Bool { ProcessInfo.processInfo.arguments.contains("-SHUITest") }

    static func load() -> [String] {
        if inMemory { return memory }
        return UserDefaults.standard.stringArray(forKey: key) ?? []
    }

    static func save(_ chars: [String]) {
        if inMemory { memory = chars } else { UserDefaults.standard.set(chars, forKey: key) }
    }
}
