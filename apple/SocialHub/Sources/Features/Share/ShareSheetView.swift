// "Share to SocialHub" (docs/specs/share-extension.md): the bottom sheet of the Share Extension,
// also shown inside the app for shares handed over without a destination and in UI tests. What is
// shared on top, then Chat / New post / New event. Chat: suggested and recent chats, a search over
// every 1:1 chat, group and community channel, and an optional message.
//
// Compiled into the app and into SocialHubShare: it uses only the theme, type, motion and avatar
// primitives (no AppModel).
//
// Web counterparts: frontend/src/lib/components/ShareIncomingSheet.tsx and ShareIncomingSheet.css.
import SwiftUI
import SocialHubKit

enum ShareSheetChoice: String, CaseIterable, Identifiable {
    case chat, post, event
    var id: String { rawValue }

    var label: String {
        switch self {
        case .chat: L10n.ShareIn.toChat
        case .post: L10n.ShareIn.toPost
        case .event: L10n.ShareIn.toEvent
        }
    }

    /// The app's section icons (Figma artwork in the asset catalog).
    var asset: String {
        switch self {
        case .chat: "figma-people-imgBiChatDotsFill"
        case .post: "figma-people-imgFamiconsGlobeOutline"
        case .event: "figma-people-imgBoxiconsCalendarEventFilled"
        }
    }
}

struct ShareSheetView: View {
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced

    let share: IncomingShare
    let targets: [ShareTarget]
    var suggestedChat: String? = nil
    /// Nil: ready. Otherwise a message instead of the choices (signed out, unreadable, …).
    var blocked: String? = nil
    var busy = false
    var status: String? = nil
    let finish: (ShareDestination) -> Void
    let close: () -> Void

    @State private var choice: ShareSheetChoice = .chat
    @State private var query = ""
    @State private var selected: String?
    @State private var message = ""
    @State private var visible = false
    @State private var configured = false

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .bottom) {
                Rectangle().fill(.ultraThinMaterial).overlay(Color.black.opacity(0.28))
                    .ignoresSafeArea()
                    .onTapGesture { if !busy { close() } }
                    .accessibilityHidden(true)
                sheet
                    .frame(maxWidth: 560)
                    .frame(maxHeight: proxy.size.height * 0.92)
                    .background(theme.page)
                    .clipShape(UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24))
                    .shadow(color: theme.shadow, radius: 16, y: -4)
                    .offset(y: visible || reduced ? 0 : proxy.size.height)
                    .opacity(visible ? 1 : 0)
                    .accessibilityAddTraits(.isModal)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        }
        .onAppear {
            if !configured {
                configured = true
                choice = share.isEventPage ? .event : .chat
                selected = suggestedChat.flatMap { id in targets.contains { $0.id == id } ? id : nil }
            }
            withAnimation(reduced ? .easeOut(duration: 0.14) : .timingCurve(0.215, 0.61, 0.355, 1, duration: 0.26)) { visible = true }
        }
        .onKeyPress(.escape) {
            if !busy { close() }
            return .handled
        }
        .accessibilityAction(.escape) { if !busy { close() } }
    }

    private var sheet: some View {
        VStack(spacing: 0) {
            Capsule().fill(theme.muted.opacity(0.5)).frame(width: 44, height: 4).padding(.top, 8).padding(.bottom, 6)
                .accessibilityHidden(true)
            HStack {
                Text(L10n.ShareIn.title).font(.lexend(20, .bold)).foregroundStyle(theme.ink)
                    .accessibilityAddTraits(.isHeader).accessibilityIdentifier("share-sheet-title")
                Spacer(minLength: 8)
                Button(action: close) {
                    Image(systemName: "xmark").font(.system(size: 18, weight: .medium)).foregroundStyle(theme.ink)
                        .frame(width: 44, height: 44).background(Circle().fill(theme.surfaceStrong))
                }
                .buttonStyle(ShareSheetPress())
                .disabled(busy)
                .accessibilityLabel(L10n.Common.close)
                .accessibilityIdentifier("share-close")
            }
            .padding(.horizontal, 16).padding(.bottom, 10)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    preview
                    if let blocked {
                        Text(blocked).font(.lexend(15.2)).foregroundStyle(theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("share-blocked")
                    } else {
                        choices
                        switch choice {
                        case .chat: chatPane
                        case .post: hintPane(L10n.ShareIn.postHint, enabled: true, destination: .post)
                        case .event:
                            hintPane(share.allowsEvent ? L10n.ShareIn.eventHint : L10n.ShareIn.eventOnlyLinks,
                                     enabled: share.allowsEvent, destination: .event)
                        }
                    }
                    if let status, !status.isEmpty {
                        Text(status).font(.lexend(14.4)).foregroundStyle(theme.ink)
                            .accessibilityIdentifier("share-status")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(16)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.ShareIn.title)
        .accessibilityIdentifier("share-sheet")
    }

    // MARK: What is shared

    private var preview: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol(share.kinds.first ?? .file))
                .font(.system(size: 20, weight: .semibold)).foregroundStyle(theme.accent)
                .frame(width: 44, height: 44)
                .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(theme.accentSoft))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(previewTitle).font(.lexend(15.2, .semibold)).foregroundStyle(theme.ink).lineLimit(2)
                if let detail = previewDetail {
                    Text(detail).font(.lexend(13.6)).foregroundStyle(theme.muted).lineLimit(2)
                }
                Text(share.kinds.map(label).joined(separator: " · ") + " · " + L10n.ShareIn.items(count: share.itemCount))
                    .font(.lexend(12.8)).foregroundStyle(theme.muted)
                if share.isEventPage {
                    Text(L10n.ShareIn.eventPage).font(.lexend(12.8, .semibold)).foregroundStyle(theme.accent)
                        .accessibilityIdentifier("share-event-page")
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surface))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("share-preview")
    }

    private var previewTitle: String {
        share.title ?? share.url?.host ?? share.text.map { String($0.prefix(120)) } ?? share.files.first?.name ?? L10n.ShareIn.title
    }

    private var previewDetail: String? {
        if share.title != nil, let url = share.url { return url.absoluteString }
        if share.files.count > 1 || (share.files.count == 1 && share.url != nil) { return share.files.map(\.name).joined(separator: ", ") }
        return nil
    }

    private func symbol(_ kind: SharedItemKind) -> String {
        switch kind {
        case .link: "link"
        case .text: "text.alignleft"
        case .image: "photo"
        case .video: "video"
        case .pdf: "doc.richtext"
        case .file: "doc"
        }
    }

    private func label(_ kind: SharedItemKind) -> String {
        switch kind {
        case .link: L10n.ShareIn.itemLink
        case .text: L10n.ShareIn.itemText
        case .image: L10n.ShareIn.itemPhoto
        case .video: L10n.ShareIn.itemVideo
        case .pdf: L10n.ShareIn.itemPdf
        case .file: L10n.ShareIn.itemFile
        }
    }

    // MARK: Choices

    private var choices: some View {
        HStack(spacing: 8) {
            ForEach(ShareSheetChoice.allCases) { option in
                let active = option == choice
                Button {
                    withAnimation(reduced ? Motion.fade : Motion.small) { choice = option }
                } label: {
                    VStack(spacing: 6) {
                        Image(option.asset).renderingMode(.template).resizable().aspectRatio(contentMode: .fit)
                            .frame(width: 24, height: 24)
                            .accessibilityHidden(true)
                        Text(option.label).font(.lexend(13.6, .semibold)).lineLimit(1).minimumScaleFactor(0.8)
                    }
                    .foregroundStyle(active ? theme.inverse : theme.ink)
                    .frame(maxWidth: .infinity, minHeight: 64)
                    .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(active ? theme.accent : theme.surfaceStrong))
                }
                .buttonStyle(ShareSheetPress())
                .disabled(busy)
                .accessibilityAddTraits(active ? .isSelected : [])
                .accessibilityIdentifier("share-dest-\(option.rawValue)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.ShareIn.a11yDestinations)
    }

    // MARK: Chat

    private var chatPane: some View {
        let sections = ShareTargetList.sections(targets, suggestedChat: suggestedChat, query: query)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(theme.muted).accessibilityHidden(true)
                TextField(L10n.ShareIn.search, text: $query)
                    .font(.lexend(15.2)).foregroundStyle(theme.ink)
                    .textFieldStyle(.plain)
                    .autocorrectionDisabled()
                    .accessibilityIdentifier("share-search")
            }
            .padding(.horizontal, 14).frame(minHeight: 44)
            .background(Capsule().fill(theme.surfaceStrong))
            if targets.isEmpty {
                Text(L10n.ShareIn.noChats).font(.lexend(14.4)).foregroundStyle(theme.muted)
            } else if !query.trimmingCharacters(in: .whitespaces).isEmpty && sections.recent.isEmpty {
                Text(L10n.ShareIn.noResults(query: query.trimmingCharacters(in: .whitespaces)))
                    .font(.lexend(14.4)).foregroundStyle(theme.muted).accessibilityIdentifier("share-no-results")
            }
            if !sections.suggested.isEmpty {
                heading(L10n.ShareIn.suggested)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(alignment: .top, spacing: 14) {
                        ForEach(sections.suggested) { target in suggestedButton(target) }
                    }
                    .padding(.vertical, 2)
                }
            }
            if !sections.recent.isEmpty {
                heading(L10n.ShareIn.recent)
                VStack(spacing: 4) {
                    ForEach(sections.recent.prefix(60)) { target in row(target) }
                }
            }
            TextField(L10n.ShareIn.message, text: $message, axis: .vertical)
                .font(.lexend(15.2)).foregroundStyle(theme.ink)
                .textFieldStyle(.plain)
                .lineLimit(1...5)
                .padding(12)
                .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(theme.surfaceStrong))
                .accessibilityIdentifier("share-message")
            HStack {
                Spacer()
                primary(busy ? L10n.ShareIn.sending : L10n.Common.send, identifier: "share-send", enabled: selected != nil && !busy) {
                    guard let selected else { return }
                    let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
                    finish(.chat(id: selected, message: text.isEmpty ? nil : text))
                }
            }
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(.lexend(13, .semibold)).foregroundStyle(theme.muted).accessibilityAddTraits(.isHeader)
    }

    private func kindLabel(_ target: ShareTarget) -> String {
        switch target.kind {
        case .direct: L10n.ShareIn.kindDirect
        case .group: L10n.ShareIn.kindGroup
        case .channel: L10n.ShareIn.kindChannel
        }
    }

    private func suggestedButton(_ target: ShareTarget) -> some View {
        let active = selected == target.id
        return Button { selected = active ? nil : target.id } label: {
            VStack(spacing: 6) {
                avatar(target, size: 56, active: active)
                Text(target.title).font(.lexend(12.8, active ? .semibold : .regular)).foregroundStyle(theme.ink)
                    .lineLimit(2).multilineTextAlignment(.center).frame(width: 72)
            }
        }
        .buttonStyle(ShareSheetPress())
        .disabled(busy)
        .accessibilityLabel(L10n.ShareIn.a11yChat(title: target.title, kind: kindLabel(target)))
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("share-suggested-\(target.id)")
    }

    private func row(_ target: ShareTarget) -> some View {
        let active = selected == target.id
        return Button { selected = active ? nil : target.id } label: {
            HStack(spacing: 12) {
                avatar(target, size: 40, active: false)
                VStack(alignment: .leading, spacing: 2) {
                    Text(target.title).font(.lexend(15.2, .medium)).foregroundStyle(theme.ink).lineLimit(1)
                    Text(target.subtitle.map { "\(kindLabel(target)) · \($0)" } ?? kindLabel(target))
                        .font(.lexend(12.8)).foregroundStyle(theme.muted).lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: active ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22)).foregroundStyle(active ? theme.accent : theme.line)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(active ? theme.accentSoft : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(ShareSheetPress())
        .disabled(busy)
        .accessibilityLabel(L10n.ShareIn.a11yChat(title: target.title, kind: kindLabel(target)))
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("share-chat-\(target.id)")
    }

    @ViewBuilder private func avatar(_ target: ShareTarget, size: CGFloat, active: Bool) -> some View {
        ZStack {
            if let person = target.personId {
                GeneratedAvatarFill(personId: person)
            } else {
                theme.accentSoft
                Image(systemName: target.kind == .channel ? "number" : "person.3.fill")
                    .font(.system(size: size * 0.36, weight: .semibold)).foregroundStyle(theme.accent)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .overlay(Circle().stroke(active ? theme.accent : Color.clear, lineWidth: 3))
        .overlay(alignment: .bottomTrailing) {
            if active {
                Image(systemName: "checkmark.circle.fill").font(.system(size: 18)).foregroundStyle(theme.accent)
                    .background(Circle().fill(theme.page))
            }
        }
        .accessibilityHidden(true)
    }

    // MARK: Post and event

    private func hintPane(_ text: String, enabled: Bool, destination: ShareDestination) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(text).font(.lexend(14.4)).foregroundStyle(theme.ink).fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("share-hint")
            HStack {
                Spacer()
                primary(L10n.ShareIn.openComposer, identifier: "share-continue", enabled: enabled && !busy) { finish(destination) }
            }
        }
    }

    private func primary(_ title: String, identifier: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.lexend(16, .semibold)).foregroundStyle(theme.inverse)
                .padding(.horizontal, 22).frame(minHeight: 44)
                .background(Capsule().fill(enabled ? theme.accent : theme.muted.opacity(0.5)))
        }
        .buttonStyle(ShareSheetPress())
        .disabled(!enabled)
        .accessibilityIdentifier(identifier)
    }
}

/// Press feedback like the app's `PressableStyle` (the extension doesn't carry the app's styles).
struct ShareSheetPress: ButtonStyle {
    @Environment(\.reducedMotion) private var reduced
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduced ? 0.97 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}
