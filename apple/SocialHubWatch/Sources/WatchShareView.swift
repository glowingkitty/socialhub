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
