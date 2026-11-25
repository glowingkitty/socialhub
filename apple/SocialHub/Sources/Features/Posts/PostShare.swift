// Web counterparts: frontend/src/lib/components/PostShare.tsx and PostShare.css,
// frontend/src/lib/post-share-route.ts, frontend/src/lib/fixture-messages.ts.
import SwiftUI
import SocialHubKit

struct SharedPostLink {
    private static let origin = URL(string: "https://socialhub-ui-demo.vercel.app")!

    static func url(for postID: String) -> URL {
        origin.appending(path: "p", directoryHint: .isDirectory).appending(component: postID, directoryHint: .notDirectory)
    }

    static func postID(from url: URL) -> String? {
        let components = url.pathComponents
        guard url.scheme == "https", url.host == origin.host, components.count == 3,
              components[1] == "p", !components[2].isEmpty else { return nil }
        return components[2]
    }
}

struct PostShare: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.shellMetrics) private var metrics
    let postID: String

    @State private var selected: Set<String> = []
    @State private var copyStatus = ""
    @State private var confirmation = ""
    @State private var qr: CGImage?

    private var url: URL { SharedPostLink.url(for: postID) }

    var body: some View {
        let chats = ChatMessages.recipients(model.state.conversations)
        VStack(alignment: .leading, spacing: 8) {
            Text("Share post").font(.lexend(14, .bold)).accessibilityAddTraits(.isHeader)
            HStack(spacing: 6) {
                ScrollView(.horizontal) {
                    Text(url.absoluteString)
                        .textSelection(.enabled)
                        .font(.lexend(16))
                        .fixedSize()
                }
                .scrollIndicators(.hidden)
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(theme.page, in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(theme.line))
                .accessibilityIdentifier("post-share-link")
                Button {
                    copyStatus = Pasteboard.copy(url.absoluteString) ? "Copied" : "Couldn’t copy"
                } label: {
                    actionLabel(copyStatus.isEmpty ? "Copy" : copyStatus)
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("post-share-copy")
                ShareLink(item: url) {
                    actionLabel("Share via…")
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("post-share-system")
            }
            Group {
                if let qr {
                    Image(qr, scale: 1, label: Text("QR code for this post"))
                        .interpolation(.none)
                        .resizable()
                        .frame(width: 156, height: 156)
                        .padding(20)
                        .accessibilityIdentifier("post-share-qr")
                } else {
                    Color.clear.frame(width: 196, height: 196)
                }
            }
            .background(.white, in: RoundedRectangle(cornerRadius: 4))
            .frame(maxWidth: .infinity)
            if !chats.isEmpty {
                Text("Recent contacts and groups").font(.lexend(14, .bold))
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: 4) {
                        ForEach(chats) { chat in recipient(chat) }
                    }
                    .padding(2)
                    .padding(.bottom, 3)
                }
                .scrollIndicators(.hidden)
                HStack {
                    Text(confirmation).font(.lexend(13)).accessibilityIdentifier("post-share-confirmation")
                    Spacer()
                    Button { send(to: chats) } label: { actionLabel("Send") }
                        .buttonStyle(.pressable)
                        .disabled(selected.isEmpty)
                        .opacity(selected.isEmpty ? 0.5 : 1)
                        .accessibilityIdentifier("post-share-send")
                }
                .padding(.leading, metrics.wide ? 0 : 30)
            }
        }
        .foregroundStyle(theme.ink)
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(theme.surface)
        .overlay(alignment: .top) { Rectangle().fill(theme.line).frame(height: 1) }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("post-share-panel-\(postID)")
        .task(id: postID) { qr = ProfileQRCode.image(for: url.absoluteString) }
    }

    private func actionLabel(_ text: String) -> some View {
        Text(text)
            .font(.lexend(13))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(theme.accentSoft, in: Capsule())
    }

    private func recipient(_ chat: Conversation) -> some View {
        let group = chat.personIds.count > 1
        let checked = selected.contains(chat.id)
        let person = model.chatPartner(chat)
        return Button {
            if checked { selected.remove(chat.id) } else { selected.insert(chat.id) }
            confirmation = ""
        } label: {
            VStack(spacing: 4) {
                Group {
                    if group {
                        IconView(.people, size: 26)
                            .frame(width: 36, height: 36)
                            .background(theme.accentSoft, in: RoundedRectangle(cornerRadius: 10))
                    } else {
                        Avatar(path: person?.avatar, size: 36, id: person?.id, name: person?.name)
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if checked {
                        Image(systemName: "checkmark")
                            .font(.system(size: 9, weight: .bold))
                            .frame(width: 17, height: 17)
                            .foregroundStyle(theme.surface)
                            .background(theme.ink, in: Circle())
                            .offset(x: 3, y: 2)
                    }
                }
                Text(chat.title).font(.lexend(12)).multilineTextAlignment(.center)
            }
            .padding(4)
            .frame(width: 74)
            .frame(minHeight: 70, alignment: .top)
            .background(theme.page, in: RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.pressable)
        .accessibilityLabel(group ? "\(chat.title), group" : chat.title)
        .accessibilityAddTraits(checked ? .isSelected : [])
        .accessibilityIdentifier("post-share-recipient-\(chat.id)")
    }

    private func send(to chats: [Conversation]) {
        let recipients = chats.filter { selected.contains($0.id) }
        guard !recipients.isEmpty else { return }
        model.sendSharedPost(url, to: recipients.map(\.id))
        let names = ListFormatter.localizedString(byJoining: recipients.map(\.title))
        confirmation = "Sent to \(names)."
        selected.removeAll()
    }
}
