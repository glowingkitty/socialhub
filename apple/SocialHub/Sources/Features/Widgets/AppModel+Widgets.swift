// Widgets (docs/specs/widgets.md): the app chooses what the widgets show from what this device has
// already decrypted (the chat list, the feed and your events; kit `WidgetContent`), adds small
// pictures it already has (profile pictures, group photos, post thumbnails), seals the record into
// the App Group (`WidgetContainer`) and reloads only the widget kinds whose content changed. Nothing
// is fetched or sent for the widgets. Message text only with "Show message previews in widgets";
// nothing personal while app lock is on or signed out. Images the system's Sensitive Content
// Warning flags are left out. Refreshed a moment after the chats, feed or events change and when
// the app becomes active or goes to the background; cleared at sign-out and account deletion.
//
// Web counterpart: none (widgets are native-only).
import CoreGraphics
import Foundation
import ImageIO
import SocialHubKit
import SwiftUI
import UniformTypeIdentifiers
import WidgetKit

extension AppModel {
    /// UI tests write no record (they never touch the real Keychain item) unless `-SHWidgets`.
    private static var widgetsOff: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        return arguments.contains("-SHUITest") && !arguments.contains("-SHWidgets")
    }

    var widgetPreviews: Bool {
        get { settings.widgetPreviews == true }
        set {
            settings.widgetPreviews = newValue ? true : nil
            scheduleWidgetRefresh(immediately: true)
        }
    }

    /// After the chats, feed, events, settings or app lock changed: a new record a moment later.
    func scheduleWidgetRefresh(immediately: Bool = false) {
        guard !Self.widgetsOff else { return }
        widgetRefreshTask?.cancel()
        widgetRefreshTask = Task { [weak self] in
            if !immediately { try? await Task.sleep(for: .milliseconds(900)) }
            guard let self, !Task.isCancelled else { return }
            await self.refreshWidgets()
        }
    }

    func refreshWidgets() async {
        guard !Self.widgetsOff, ProtectedData.available, let store = WidgetContainer.store(creatingKey: true) else { return }
        let snapshot = await widgetSnapshot()
        guard !Task.isCancelled else { return }
        let previous = widgetSaved ?? store.read()
        var compared = snapshot
        compared.savedAt = previous?.savedAt ?? snapshot.savedAt
        let kinds = compared.changedKinds(from: previous)
        guard !kinds.isEmpty else { return }
        do {
            try store.write(snapshot)
            widgetSaved = snapshot
            for kind in kinds { WidgetCenter.shared.reloadTimelines(ofKind: kind.rawValue) }
        } catch {
            widgetSaved = nil
        }
    }

    /// Sign-out, account deletion, "Remove this device's data": the record, its key and the widgets.
    func clearWidgets() {
        widgetRefreshTask?.cancel()
        widgetRefreshTask = nil
        widgetSaved = nil
        widgetPictures.removeAll()
        WidgetContainer.store()?.clear()
        WidgetKeychain.delete()
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func widgetSnapshot() async -> WidgetSnapshot {
        let palette = settings.palette
        if appLock.hidesContent { return .empty(.locked, palette: palette) }
        if guest.isLive, guest.live?.isSignedIn != true { return .empty(.signedOut, palette: palette) }
        let now = Date()
        let previews = widgetPreviews
        let muted = { (chat: Conversation) in ChatActions.isMuted(chat, now: now) }
        let chats = WidgetContent.chats(state.conversations, now: now, isBlocked: { self.isBlocked($0) }).map { chat in
            WidgetContent.chat(chat, showsPreviews: previews, muted: muted(chat),
                               preview: { ChatList.preview(chat, name: { self.person($0)?.name ?? $0 }) },
                               picture: widgetChatPicture(chat))
        }
        let candidates = WidgetContent.posts(withoutBlocked(state.posts).filter { !isFiller(post: $0) },
                                             people: shownPeople, me: state.me, isBlocked: { self.isBlocked($0) })
        var posts: [WidgetSnapshot.Post] = []
        for post in candidates {
            let author = person(post.authorId)
            posts.append(WidgetContent.post(post, author: author?.name ?? "",
                                            authorPicture: author.flatMap { widgetPersonPicture($0) },
                                            thumbnail: await widgetPostThumbnail(post)))
        }
        let events = WidgetContent.events(state.events, now: now, isBlocked: { self.isBlocked($0) })
        if widgetPictures.count > 96 { widgetPictures.removeAll() }
        return WidgetSnapshot(status: .ready, savedAt: now, palette: palette, showsPreviews: previews, chats: chats,
                              unreadTotal: WidgetContent.unreadTotal(state.conversations, isMuted: muted),
                              posts: posts, events: events)
    }

    // MARK: Pictures (only what this device already has)

    func widgetChatPicture(_ chat: Conversation) -> Data? {
        if GroupChats.isGroup(chat) {
            guard let photo = chat.group?.photo else { return nil }
            return cachedWidgetPicture("group:\(chat.id):\(photo.count)") {
                ProfileImageProcessing.avatar(photo, pixels: 64).flatMap { Self.widgetJPEG($0) }
            }
        }
        return chat.personIds.first.flatMap { person($0) }.flatMap { widgetPersonPicture($0) }
    }

    /// The person's profile picture as the app shows it (a stored picture, a demo photo, or the
    /// generated avatar), 128 px square. Pictures still loading from the server are left out.
    private func widgetPersonPicture(_ person: Person) -> Data? {
        // A drawing (Lockdown mode) stands in for every picture, as in the app.
        if let drawing = DrawnPictures.shared.picture(person.id) {
            return cachedWidgetPicture("drawing:\(person.id):\(drawing.hashValue)") {
                let renderer = ImageRenderer(content: DrawnPictureFill(picture: drawing).frame(width: 64, height: 64))
                renderer.scale = 2
                return renderer.cgImage.flatMap { Self.widgetJPEG($0) }
            }
        }
        return cachedWidgetPicture("person:\(person.id):\(person.avatar)") {
            if let data = ProfileImageStore.shared.data(person.avatar) {
                return ProfileImageProcessing.avatar(data, pixels: 64).flatMap { Self.widgetJPEG($0) }
            }
            if ProfileImageStore.isLoading(person.avatar) || person.avatar.hasPrefix("http") { return nil }
            let renderer = ImageRenderer(content: Avatar(path: person.avatar, size: 64, id: person.id, name: person.name)
                .environment(\.theme, Theme.fallback))
            renderer.scale = 2
            return renderer.cgImage.flatMap { Self.widgetJPEG($0) }
        }
    }

    /// The first photo or video frame of a post, 160 px square; left out when the system's
    /// Sensitive Content Warning flags it (the app would blur it).
    private func widgetPostThumbnail(_ post: Post) async -> Data? {
        let key = "post:\(post.id):\(post.revision ?? 0)"
        if let cached = widgetPictures[key] { return cached }
        var thumbnail: Data?
        if let attachment = liveMedia[post.id]?.first,
           let url = postMedia.available(attachment, [.thumb, .poster, .feed]), let data = try? Data(contentsOf: url) {
            thumbnail = ProfileImageProcessing.avatar(data, pixels: 80).flatMap { Self.widgetJPEG($0) }
        } else if post.live != true, let path = post.image ?? post.video, !path.hasPrefix("http") {
            let renderer = ImageRenderer(content: WebPhoto(path: path, placeholderKey: post.id, video: post.video != nil)
                .frame(width: 80, height: 80).clipped().environment(\.theme, Theme.fallback))
            renderer.scale = 2
            thumbnail = renderer.cgImage.flatMap { Self.widgetJPEG($0) }
        }
        if let data = thumbnail, checksImages(from: post.authorId),
           await SensitiveContent.shared.isSensitive("widget:\(key)", data: data) {
            thumbnail = nil
        }
        widgetPictures[key] = thumbnail
        return thumbnail
    }

    private func cachedWidgetPicture(_ key: String, make: () -> Data?) -> Data? {
        if let cached = widgetPictures[key] { return cached }
        let data = make()
        if let data { widgetPictures[key] = data }
        return data
    }

    private static func widgetJPEG(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.72] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? data as Data : nil
    }

    // MARK: Links

    /// `socialhub://widget/…`: the chat (with the composer for Message), the post, the event or
    /// the section. Waits for the account like the contact actions; app lock covers it as usual.
    func openWidgetLink(_ link: WidgetLink) {
        Task { @MainActor in
            if guest.isLive, let live = guest.live {
                await live.start()
                guard live.isSignedIn else { return }
            }
            switch link {
            case .chat(let id), .compose(let id):
                guard state.conversations.contains(where: { $0.id == id }) else {
                    if section != .chats { prepareSwitch(to: .chats); select(.chats) }
                    return
                }
                if section != .chats { prepareSwitch(to: .chats); select(.chats) }
                if case .compose = link { widgetComposeChat = id }
                show(.chat(id))
            case .post(let id):
                if section != .posts { prepareSwitch(to: .posts); select(.posts) }
                show(.post(id))
            case .event(let id):
                if section != .events { prepareSwitch(to: .events); select(.events) }
                show(.event(id))
            case .section(let target):
                let next: AppSection = switch target {
                case .chats: .chats
                case .posts: .posts
                case .events: .events
                case .people: .people
                }
                if section != next { prepareSwitch(to: next); select(next) }
            }
        }
    }
}

/// Settings → Privacy: "Show message previews in widgets" (off by default; iPhone, iPad and Mac).
struct WidgetPreviewSettingView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                model.widgetPreviews.toggle()
            } label: {
                HStack {
                    Text(L10n.Widgets.settingTitle).font(.lexend(13.3))
                    Spacer()
                    Text(model.widgetPreviews ? L10n.Common.on : L10n.Common.off).font(.lexend(12.8))
                        .foregroundStyle(theme.muted)
                }
                .foregroundStyle(theme.ink)
                .padding(.vertical, 10)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityValue(model.widgetPreviews ? L10n.Common.on : L10n.Common.off)
            .accessibilityIdentifier("widget-previews-setting")
            Text(model.appLock.hidesContent ? L10n.Widgets.settingPaused : L10n.Widgets.settingSummary)
                .font(.lexend(10.4)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("widget-previews-summary")
        }
    }
}
