// Web counterparts: frontend/src/lib/components/ChatPhotoProtection.tsx and .css.
import ImageIO
import SwiftUI
import SocialHubKit

struct StrangerPhotoSetting: View {
    @Environment(\.theme) private var theme
    @AppStorage("blockStrangerNudes") private var enabled = true

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            Button { enabled.toggle() } label: {
                HStack {
                    Text(L10n.Chats.blockStrangerNudity).font(.lexend(13.3))
                    Spacer()
                    Image(systemName: enabled ? "checkmark.square.fill" : "square")
                        .foregroundStyle(theme.accent)
                }
                .foregroundStyle(theme.ink)
                .contentShape(Rectangle())
            }
            .buttonStyle(.pressableFlat)
            .accessibilityValue(enabled ? L10n.Common.on : L10n.Common.off)
            .accessibilityIdentifier("block-stranger-nudes")
            Text(L10n.Chats.strangerPhotoNote)
                .font(.lexend(10.4)).foregroundStyle(theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 8)
    }
}

extension AppModel {
    func isStrangerPhoto(_ message: Message, index: Int) -> Bool {
        message.media?[safe: index]?.kind == .image && message.authorId != "me"
            && person(message.authorId)?.connected != true
    }
}

private enum StrangerPhotoResult: Equatable { case checking, clear, sensitive, unavailable }

private struct StrangerPhotoGuard: ViewModifier {
    let key: String
    let enabled: Bool
    let communitySender: String?
    let image: CGImage?
    let data: Data?
    var coveredChanged: (Bool) -> Void

    private enum Input: Equatable {
        case image(ObjectIdentifier)
        case bytes(Data)
    }

    private struct Scan: Equatable {
        let key: String
        let enabled: Bool
        let input: Input?
    }

    @State private var completed: Scan?
    @State private var result: StrangerPhotoResult = .checking
    @State private var revealedKey: String?

    func body(content: Content) -> some View {
        let input = data.map(Input.bytes) ?? image.map { Input.image(ObjectIdentifier($0)) }
        let scan = Scan(key: key, enabled: enabled, input: input)
        let status: StrangerPhotoResult = completed == scan ? result : .checking
        let hidden = enabled && revealedKey != key && (input != nil || communitySender != nil) && status != .clear
        return content
            .blur(radius: hidden ? 36 : 0, opaque: true)
            .allowsHitTesting(!hidden)
            .overlay {
                if hidden { notice(status) }
            }
            .onChange(of: hidden, initial: true) { _, value in coveredChanged(value) }
            .task(id: scan) {
                guard enabled, input != nil, !SensitiveContent.shared.revealed.contains(key) else {
                    if SensitiveContent.shared.revealed.contains(key) { revealedKey = key }
                    return
                }
                let bytes = data ?? image.flatMap(Self.encode)
                let verdict: StrangerPhotoResult
                do {
                    guard let bytes else { throw URLError(.cannotDecodeContentData) }
                    if let sender = communitySender {
                        if let sensitive = await CommunityReviewBudget.shared.still(bytes, sender: sender) {
                            verdict = sensitive ? .sensitive : .clear
                        } else {
                            verdict = .unavailable
                        }
                    } else {
                        verdict = try await PrivatePhotoChecks.shared.isSensitive(bytes) ? .sensitive : .clear
                    }
                } catch {
                    verdict = .unavailable
                }
                guard !Task.isCancelled else { return }
                result = verdict
                completed = scan
            }
    }

    private func notice(_ status: StrangerPhotoResult) -> some View {
        VStack(spacing: 5) {
            Text(status == .checking ? L10n.Chats.photoProtectionChecking :
                 status == .sensitive ? L10n.Chats.photoProtectionSensitive : L10n.Chats.photoProtectionUnavailable)
                .font(.lexend(12, .semibold)).foregroundStyle(.white)
                .multilineTextAlignment(.center)
            if status != .checking {
                Button {
                    SensitiveContent.shared.reveal(key)
                    revealedKey = key
                } label: {
                    Text(L10n.Chats.photoProtectionReveal).font(.lexend(12, .semibold)).foregroundStyle(.black)
                        .padding(.horizontal, 12).frame(minHeight: 34)
                        .background(Capsule().fill(.white))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("chat-photo-tap-to-reveal")
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.black.opacity(0.45))
    }

    private static func encode(_ image: CGImage) -> Data? {
        let output = NSMutableData()
        guard let writer = CGImageDestinationCreateWithData(output, "public.jpeg" as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(writer, image, nil)
        return CGImageDestinationFinalize(writer) ? output as Data : nil
    }
}

extension View {
    func strangerPhotoGuard(key: String, enabled: Bool, image: CGImage? = nil, data: Data? = nil, communitySender: String? = nil,
                            coveredChanged: @escaping (Bool) -> Void = { _ in }) -> some View {
        modifier(StrangerPhotoGuard(key: key, enabled: enabled, communitySender: communitySender, image: image, data: data, coveredChanged: coveredChanged))
    }
}
