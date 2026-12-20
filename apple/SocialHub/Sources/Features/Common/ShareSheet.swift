// The one share sheet (owner request, 20 Dec 2026): a bottom sheet over the blurred page with the
// QR code of the short link, the link in a readable, typeable, copyable row, and the recent chats
// to send it to. Spaces, events, projects, profiles and posts all share through it; Repost and
// Quote only appear for posts.
//
// Web counterparts: frontend/src/lib/components/ShareSheet.tsx and ShareSheet.css (+ GatheringShare,
// PostShare, ProfileShareSheet, ShareRecipients), frontend/src/lib/short-link.ts.
import SwiftUI
import SocialHubKit

struct ShareSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    let heading: String
    /// The short link to make as the sheet opens; nil when `link` is already known.
    var kind: ShortLinkKind? = nil
    var id = ""
    /// A link the caller already has (a private post's key link, a project's long link).
    var link: String? = nil
    /// The caller is still making `link`.
    var pendingLink = false
    /// Shown when the short link cannot be made (a public post's `/p/<id>`), instead of an error.
    var fallbackLink: String? = nil
    var linkLabel: String
    /// What a chat message carries: the long link keeps its card in the chat.
    var recipientLink: URL
    var chats: [Conversation] = []
    var shared: SharedItem? = nil
    /// Repost and Quote: posts only.
    var postActions = false
    var note: String? = nil
    var identifier = "share-sheet"
    var extra: AnyView? = nil
    let close: () -> Void

    @State private var short: String?
    @State private var failed = false
    @State private var attempt = 0
    @State private var qr: CGImage?
    @State private var status = ""
    @State private var enlarged = false

    private var shown: String? { link ?? short ?? (failed ? fallbackLink : nil) }
    private var pending: Bool { link == nil && kind != nil && short == nil && !failed }
    private var errorShown: Bool { link == nil && short == nil && failed && fallbackLink == nil }

    var body: some View {
        BottomSheet(title: heading, closeIdentifier: "\(identifier)-close", closeLabel: L10n.Events.closeSharing,
                    identifier: identifier, titleIcon: "square.and.arrow.up", close: close) {
            VStack(alignment: .leading, spacing: 14) {
                if shown != nil || pending || errorShown || (link == nil && pendingLink) {
                    sectionHeading("qrcode", L10n.Sharing.linkHeading, identifier: "\(identifier)-link-heading")
                }
                if let url = shown {
                    Text(L10n.Sharing.scanOrType).font(.lexend(14.4)).foregroundStyle(theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                    qrButton(url)
                    linkRow(url)
                } else if errorShown {
                    Text(L10n.Sharing.shortLinkError).font(.lexend(14.4)).foregroundStyle(theme.ink)
                        .accessibilityIdentifier("\(identifier)-error")
                    ItemButton(title: L10n.Common.retry, identifier: "\(identifier)-retry") { attempt += 1 }
                } else if pending {
                    Text(L10n.Sharing.makingShortLink).font(.lexend(14.4)).foregroundStyle(theme.muted)
                        .accessibilityIdentifier("\(identifier)-making")
                }
                if let note {
                    Text(note).font(.lexend(14.4)).foregroundStyle(theme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("\(identifier)-note")
                }
                if let extra { extra }
                if postActions { SharePublishActions(link: recipientLink) }
                if !chats.isEmpty {
                    sectionHeading("paperplane", L10n.Sharing.recent, identifier: "\(identifier)-recent-heading")
                    RecentShareChats(chats: chats, link: recipientLink, shared: shared, showsHeading: false)
                }
            }
            .foregroundStyle(theme.ink)
        }
        .presentationBackground(.clear)
        .task(id: "\(kind?.rawValue ?? "")|\(id)|\(attempt)") { await makeShortLink() }
        .task(id: shown) { qr = shown.flatMap { $0.isEmpty ? nil : ProfileQRCode.image(for: $0) } }
        .overlay { if enlarged { enlargedQR.ignoresSafeArea().transition(.opacity) } }
    }

    private func makeShortLink() async {
        guard link == nil, let kind else { return }
        failed = false
        short = nil
        do {
            let made = try await model.shortLinkURL(kind: kind, id: id)
            if !Task.isCancelled { short = made }
        } catch {
            if !Task.isCancelled { failed = true }
        }
    }

    /// Section heading with its icon (web SectionHeader level 3).
    private func sectionHeading(_ symbol: String, _ title: String, identifier: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 17, weight: .medium)).accessibilityHidden(true)
            Text(title).font(.lexend(16, .bold)).accessibilityAddTraits(.isHeader)
        }
        .foregroundStyle(theme.ink)
        .padding(.top, 4)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(identifier)
    }

    private func qrButton(_ url: String) -> some View {
        Button { enlarged = true } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 8).fill(.white)
                if let qr {
                    Image(qr, scale: 1, label: Text(L10n.Sharing.qrFor))
                        .interpolation(.none).resizable().scaledToFit().padding(14)
                }
            }
            .frame(width: 200, height: 200)
        }
        .disabled(qr == nil)
        .buttonStyle(.pressable)
        .frame(maxWidth: .infinity)
        .accessibilityLabel(L10n.Sharing.qrFor)
        .accessibilityValue(ShortLinks.display(url))
        .accessibilityIdentifier("\(identifier)-qr")
    }

    private func linkRow(_ url: String) -> some View {
        let text = ShortLinks.display(url)
        return VStack(alignment: .leading, spacing: 8) {
            ScrollView(.horizontal) {
                Text(text).textSelection(.enabled).font(.lexend(16)).fixedSize()
                    .padding(.horizontal, 10).padding(.vertical, 8)
            }
            .scrollIndicators(.hidden)
            .background(theme.surface, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.line))
            .accessibilityLabel(linkLabel)
            .accessibilityValue(text)
            .accessibilityIdentifier("\(identifier)-link")
            HStack(spacing: 6) {
                Button {
                    status = Pasteboard.copy(url) ? L10n.Posts.copied : L10n.Posts.copyFailedShort
                } label: { pill(status == L10n.Posts.copied ? L10n.Posts.copied : L10n.Sharing.copyLink) }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("\(identifier)-copy")
                if let target = URL(string: url) {
                    ShareLink(item: target, subject: Text(heading)) { pill(L10n.Posts.shareVia) }
                        .buttonStyle(.pressable)
                        .accessibilityIdentifier("\(identifier)-system")
                }
            }
            if !status.isEmpty && status != L10n.Posts.copied {
                Text(status).font(.lexend(12.8)).foregroundStyle(theme.muted)
                    .accessibilityIdentifier("\(identifier)-status")
            }
        }
    }

    private func pill(_ title: String) -> some View {
        Text(title)
            .font(.lexend(13))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 12)
            .frame(minHeight: 36)
            .background(theme.accentSoft, in: Capsule())
    }

    private var enlargedQR: some View {
        GeometryReader { proxy in
            Button { enlarged = false } label: {
                ZStack {
                    Color.white
                    if let qr {
                        Image(qr, scale: 1, label: Text(L10n.Sharing.qrFor))
                            .interpolation(.none).resizable().scaledToFit()
                            .frame(width: min(proxy.size.width, proxy.size.height) * 0.9)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.white, ignoresSafeAreaEdges: .all)
            .accessibilityLabel(L10n.Common.close)
            .accessibilityIdentifier("\(identifier)-qr-close")
        }
    }
}

extension AppModel {
    /// The short link (full URL) of an item: made on the server for an account, from a fixed
    /// demo code in the fixture demo. A guest of the live build has no account to make one with.
    func shortLinkURL(kind: ShortLinkKind, id: String) async throws -> String {
        let origin = guest.isLive ? ShareLinks.liveOrigin : ShareLinks.demoOrigin
        let code: String
        if let live = liveItems {
            code = try await live.shortLinkCode(kind: kind, id: id)
        } else if guest.isLive {
            throw CoreError("sign_in_required")
        } else {
            code = try backend.shortLinks.shortLinkCode(kind: kind, id: id)
        }
        return ShortLinks.url(origin: origin, code: code)
    }

    /// `/s/<code>`: asks the server (the demo: this device) what the code names, then opens it
    /// the way the long link does. A code that names nothing says the link doesn't work anymore.
    func openShortLink(_ code: String) {
        Task { @MainActor in
            guard let target = await resolveShortLink(code) else {
                notify(L10n.Posts.expiredTitle)
                return
            }
            openShortLinkTarget(target)
        }
    }

    func resolveShortLink(_ code: String) async -> ShortLinkTarget? {
        guard guest.isLive else {
            var candidates: [ShortLinkTarget] = []
            for space in Set(state.spaces.map(\.id) + catalogSpaces.map(\.id)) { candidates.append(ShortLinkTarget(kind: .space, id: space)) }
            for event in state.events { candidates.append(ShortLinkTarget(kind: .event, id: event.id)) }
            for post in state.posts where post.audience == "public" { candidates.append(ShortLinkTarget(kind: .post, id: post.id)) }
            for person in state.people where person.dummy != true { candidates.append(ShortLinkTarget(kind: .profile, id: PublicProfileShare.shortLinkId(person.id))) }
            return ShortLinks.demoMatch(code: code, candidates: candidates)
        }
        guard let api = publicAPI else { return nil }
        do {
            let (data, response) = try await URLSession.shared.data(from: ShortLinks.resolveURL(api: api, code: code))
            guard (response as? HTTPURLResponse)?.statusCode == 200 else { return nil }
            return ShortLinks.target(resolved: try JSONDecoder().decode(JSONValue.self, from: data))
        } catch {
            return nil
        }
    }

    func openShortLinkTarget(_ target: ShortLinkTarget) {
        switch target.kind {
        case .event: openEvent(target.id)
        case .space: select(.spaces); push(.space(target.id))
        case .post:
            if section != .posts { select(.posts) }
            if topRoute != .post(target.id) { push(.post(target.id)) }
        case .profile:
            if let personId = PublicProfileShare.personId(shortLinkId: target.id) { openProfileLink(personId) }
        }
    }
}
