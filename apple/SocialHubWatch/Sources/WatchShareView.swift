// Frame 06: your QR code for meeting people in person. The code is the iOS share link (the
// rotating, server-signed connection link live; the sample profile link in the demo), drawn by
// `QRCodeMatrix` (watchOS has no CoreImage) as large as the screen allows, black on white with a
// two-module quiet zone, whole-pixel modules for sharp edges. A tap shows it edge to edge.
import SocialHubKit
import SwiftUI

struct ShareScreen: View {
    @Environment(WatchModel.self) private var model
    @State private var full = false
    @State private var choosing = false
    @State private var attempt = 0

    var body: some View {
        let link = model.shareLink
        ScrollView {
            VStack(spacing: 8) {
                Text(L10n.Watch.scanQr).font(WatchFont.lexend(15, .bold)).foregroundStyle(WatchColor.ink)
                QRCodeView(text: link)
                    .onTapGesture { full = true }
                    .accessibilityIdentifier("watch-qr")
                if link.isEmpty, let error = model.live?.connectionCodeError {
                    Text(error).font(WatchFont.lexend(12, .medium)).foregroundStyle(WatchColor.ink)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("watch-share-error")
                    PrimaryButton(title: L10n.Common.retry, filled: true, identifier: "watch-share-retry") { attempt += 1 }
                } else {
                    Text(link.isEmpty ? L10n.Watch.gettingCode : WatchNavigation.displayLink(link))
                        .font(WatchFont.lexend(12, .semibold)).foregroundStyle(WatchColor.ink)
                        .lineLimit(1)
                        .accessibilityIdentifier("watch-share-link")
                }
                ZStack(alignment: .top) {
                    CurvedHeader(height: 60).opacity(0.7)
                    WatchAvatar(person: model.me, size: 92)
                        .overlay(alignment: .bottomTrailing) { if model.me.verified != nil { VerifiedBadge().offset(x: 6, y: 4) } }
                }
                Text(model.live == nil ? ProfileShare.displayName(for: model.me, preset: model.sharePreset) : DisplayName.privateName(model.me))
                    .font(WatchFont.lexend(19, .bold)).foregroundStyle(WatchColor.ink)
                let methods = model.shareMethods
                if !methods.isEmpty {
                    MessengerRow(methods: methods.map { MessengerLink(name: $0.name, symbol: symbol($0.name), value: $0.value, url: nil) })
                    Button(L10n.Watch.selectShare) { choosing = true }
                        .font(WatchFont.lexend(13, .bold)).foregroundStyle(WatchColor.ink).buttonStyle(.plain)
                        .accessibilityIdentifier("watch-share-select")
                }
            }
        }
        .backHeader(model.tab.title)
        // Restarts once the account is ready and on Try again (iOS ShareProfileScreen).
        .task(id: "\(model.ready)-\(model.signedIn)-\(attempt)") { // i18n-ignore
            await model.runConnectionCodes()
        }
        .fullScreenCover(isPresented: $full) {
            QRCodeView(text: link, corner: 6)
                .padding(2)
                .background(Color.white.ignoresSafeArea())
                .onTapGesture { full = false }
                .accessibilityIdentifier("watch-qr-full")
        }
        .sheet(isPresented: $choosing) { ShareChannelsSheet() }
    }

    private func symbol(_ channel: String) -> String {
        switch channel {
        case "Phone": "phone.fill"
        case "Signal": "message.fill"
        case "Instagram": "camera.fill"
        case "Email": "envelope.fill"
        case "WhatsApp": "phone.bubble.fill"
        default: "person.crop.circle"
        }
    }
}

/// The code itself, square, filling the width it gets.
struct QRCodeView: View {
    let text: String
    var corner: CGFloat = 14
    @Environment(\.displayScale) private var scale

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            if let matrix = try? QRCodeMatrix.encode(text, correction: .low), !text.isEmpty {
                let quiet = 2
                // Whole device pixels per module, as large as fits.
                let pixels = floor(side * scale / CGFloat(matrix.size + 2 * quiet))
                let module = max(1, pixels) / scale
                let drawn = module * CGFloat(matrix.size + 2 * quiet)
                Canvas { context, _ in
                    context.fill(Path(CGRect(x: 0, y: 0, width: drawn, height: drawn)), with: .color(.white))
                    var path = Path()
                    for y in 0..<matrix.size {
                        for x in 0..<matrix.size where matrix.modules[y][x] {
                            path.addRect(CGRect(x: CGFloat(x + quiet) * module, y: CGFloat(y + quiet) * module, width: module, height: module))
                        }
                    }
                    context.fill(path, with: .color(.black))
                }
                .frame(width: drawn, height: drawn)
                .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
                .frame(width: proxy.size.width, height: proxy.size.height)
                .accessibilityElement()
                .accessibilityLabel(L10n.Watch.yourQrCode)
                .accessibilityValue("\(matrix.size) modules, \(String(format: "%.2f", module)) points each, \(Int(drawn)) points wide") // i18n-ignore: read by UI tests
            } else {
                RoundedRectangle(cornerRadius: corner).fill(Color.white.opacity(0.1))
                    .overlay(ProgressView())
            }
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// "Select what to share": the channels of the active share preset (iOS share settings).
struct ShareChannelsSheet: View {
    @Environment(WatchModel.self) private var model
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.Watch.selectShare).font(WatchFont.name)
                ForEach(ProfileShare.channels, id: \.self) { channel in
                    let on = model.sharePreset?.channels.contains(channel) == true
                    Button { model.toggleShareChannel(channel) } label: {
                        HStack {
                            Text(channel).font(WatchFont.body)
                            Spacer()
                            Image(systemName: on ? "checkmark.circle.fill" : "circle").foregroundStyle(on ? WatchColor.accent : WatchColor.muted)
                        }
                        .padding(.horizontal, 10).frame(minHeight: 36).watchCard()
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
            .foregroundStyle(WatchColor.ink)
        }
    }
}

/// Share a post, event or space (iPhone share panel): the QR code with the plain link below it.
/// Public items share their short link (`/s/<code>`). A met or close-friends post is shared only by its
/// author, with the key link the core makes; a non-public event has no link at all.
struct ShareItemScreen: View {
    @Environment(WatchModel.self) private var model
    let item: String
    @State private var link = ""
    @State private var failed = false
    @State private var full = false

    var body: some View {
        let parts = item.split(separator: ":", maxSplits: 1).map(String.init)
        let kind = parts.first ?? "", id = parts.last ?? ""
        let outcome = model.shareOutcome(kind: kind, id: id)
        ScrollView {
            VStack(spacing: 8) {
                Text(kind == "event" ? L10n.Sharing.eventTitle : kind == "space" ? L10n.Sharing.spaceTitle : L10n.Posts.sharePost)
                    .font(WatchFont.lexend(15, .bold)).foregroundStyle(WatchColor.ink)
                    .accessibilityAddTraits(.isHeader)
                if case .withheld(let why) = outcome {
                    Text(why == .onlyAuthor ? ShareLinkCopy.onlyAuthor : L10n.Watch.shareNotPublic)
                        .font(WatchFont.meta).foregroundStyle(WatchColor.muted)
                        .accessibilityIdentifier("watch-share-withheld")
                } else {
                    QRCodeView(text: link)
                        .frame(minHeight: 120)
                        .onTapGesture { if !link.isEmpty { full = true } }
                        .accessibilityLabel(L10n.Posts.a11yQr)
                        .accessibilityIdentifier("watch-share-item-qr")
                    if failed && link.isEmpty {
                        Text(L10n.Watch.shareLinkFailed).font(WatchFont.small).foregroundStyle(WatchColor.ink)
                            .multilineTextAlignment(.center)
                        PrimaryButton(title: L10n.Common.retry, filled: true, identifier: "watch-share-item-retry") { Task { await make(outcome) } }
                    } else {
                        // The whole link in plain text, wrapped, so it can be typed.
                        Text(link.isEmpty ? L10n.Watch.gettingCode : link.replacingOccurrences(of: "https://", with: ""))
                            .font(WatchFont.lexend(12, .semibold)).foregroundStyle(WatchColor.ink)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: .infinity)
                            .accessibilityLabel(L10n.Posts.a11yPostLink)
                            .accessibilityValue(link)
                            .accessibilityIdentifier("watch-share-item-link")
                    }
                }
            }
        }
        .backHeader(kind == "post" ? L10n.Common.posts : model.tab.title)
        .task(id: item) { await make(outcome) }
        .fullScreenCover(isPresented: $full) {
            QRCodeView(text: link, corner: 6).padding(2).background(Color.white.ignoresSafeArea())
                .onTapGesture { full = false }
                .accessibilityIdentifier("watch-share-item-qr-full")
        }
    }

    private func make(_ outcome: WatchShareOutcome) async {
        failed = false
        switch outcome {
        case .publicLink(let url):
            // The short link (`/s/<code>`) of a public item; the long link still works if it cannot be made.
            let parts = item.split(separator: ":", maxSplits: 1).map(String.init)
            guard parts.count == 2, let kind = ShortLinkKind(rawValue: parts[0]) else { link = url; return }
            let origin = model.live != nil ? ShareLinks.liveOrigin : ShareLinks.demoOrigin
            do {
                let code: String
                if let live = model.live {
                    guard live.isSignedIn else { link = url; return }
                    code = try await live.shortLinkCode(kind: kind, id: parts[1])
                } else {
                    code = ShortLinks.demoCode(kind: kind, id: parts[1])
                }
                link = ShortLinks.url(origin: origin, code: code)
            } catch {
                link = url
            }
        case .keyLink:
            let id = item.split(separator: ":", maxSplits: 1).last.map(String.init) ?? ""
            if let made = await model.keyShareLink(postID: id) { link = made } else { failed = true }
        case .withheld: link = ""
        }
    }
}
