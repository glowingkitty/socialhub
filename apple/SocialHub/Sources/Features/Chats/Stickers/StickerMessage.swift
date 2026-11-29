// A sticker message (docs/specs/stickers.md "Sending"): built-in stickers from the app's packs,
// own-pack stickers from the message's own (encrypted) artwork at 144 pt. Received stickers
// offer "Add this pack" when the sender shared the pack's link (opens the Telegram import with
// it) and ⋯ > "Report sticker", which sends the decrypted still frame along; afterwards the item
// reads "Reported".
//
// Web counterparts: frontend/src/lib/components/StickerMessage.tsx (+ .css)
import SwiftUI
import SocialHubKit

struct StickerMessageView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.theme) private var theme
    @Environment(\.reducedMotion) private var reduced
    let sticker: MessageSticker
    let messageId: String
    /// The chat it is in (decrypting a received own sticker, reports).
    let chatId: String?
    /// Sent by this person: no report, no "Add this pack".
    let own: Bool

    @State private var menu = false
    @State private var reporting = false
    @State private var addingPack = false
    @State private var reported = false

    private var source: StickerSource? {
        guard let ownPart = sticker.own else { return nil }
        if ownPart.libraryId == nil, chatId == nil { return nil }
        return model.stickerLibrary.messageSource(chatId: chatId ?? "", messageId: messageId, ownPart)
    }

    var body: some View {
        VStack(alignment: own ? .trailing : .leading, spacing: 6) {
            Group {
                if let source {
                    StickerView(source: source, alt: "Sticker: \(sticker.alt)", size: 144)
                } else {
                    WebPhoto(path: sticker.src, contentMode: .fit)
                        .frame(width: 144, height: 144)
                        .accessibilityLabel("Sticker: \(sticker.alt)")
                }
            }
            .shadow(color: theme.ink.opacity(0.22), radius: 1.5, x: 0, y: 2)
            if !own { actions }
        }
        .coverPresentation(isPresented: $reporting) {
            ReportPostDialog(kind: .message, noun: "sticker", encrypted: true, close: { reporting = false }) { reason, note in
                try await model.reportSticker(sticker, messageId: messageId, chatId: chatId, source: source,
                                              reason: reason, note: note)
                reported = true
            }
            .environment(model)
            .environment(\.theme, theme)
            .environment(\.reducedMotion, reduced)
            .presentationBackground(.clear)
        }
        .coverPresentation(isPresented: $addingPack) {
            StickerPacksSheet(close: { addingPack = false }, importLink: sticker.own?.pack?.link)
                .environment(model)
                .environment(\.theme, theme)
                .environment(\.reducedMotion, reduced)
                .presentationBackground(.clear)
        }
    }

    private var actions: some View {
        HStack(spacing: 6) {
            if sticker.own?.pack != nil {
                Button { addingPack = true } label: {
                    Text("Add this pack").font(.lexend(12.8, .medium)).foregroundStyle(theme.ink)
                        .padding(.horizontal, 12).frame(minHeight: 32)
                        .background(Capsule().fill(theme.surface))
                        .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("sticker-add-pack")
            }
            Button { menu.toggle() } label: {
                Text("⋯").font(.lexend(16, .bold)).foregroundStyle(theme.ink)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(theme.surface))
                    .overlay(Circle().strokeBorder(theme.line, lineWidth: 1))
            }
            .buttonStyle(.pressable)
            .accessibilityLabel("More for this sticker")
            .accessibilityValue(menu ? "expanded" : "collapsed")
            .accessibilityIdentifier("sticker-more")
            if menu {
                Button {
                    menu = false
                    reporting = true
                } label: {
                    Text(reported ? "Reported" : "Report sticker").font(.lexend(12.8, .medium))
                        .foregroundStyle(reported ? theme.muted : Color.hex(0xa52a2a))
                        .padding(.horizontal, 12).frame(minHeight: 32)
                        .background(Capsule().fill(theme.surface))
                        .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
                }
                .buttonStyle(.pressable)
                .disabled(reported)
                .accessibilityIdentifier("sticker-report")
                .transition(.opacity)
            }
        }
    }
}
