// A sticker message (docs/specs/stickers.md "Sending"): built-in stickers from the app's packs,
// own-pack stickers from the message's own (encrypted) artwork at 144 pt. Received stickers
// offer "Add this pack" when the sender shared the pack's link (opens the Telegram import with
// it) and the ⋯ menu > "Report sticker", which sends the decrypted still frame along; afterwards the item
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
    var coverImported = false

    @State private var reporting = false
    @State private var addingPack = false
    @State private var reported = false
    @State private var opened = false

    private var source: StickerSource? {
        guard let ownPart = sticker.own else { return nil }
        if ownPart.libraryId == nil, chatId == nil { return nil }
        return model.stickerLibrary.messageSource(chatId: chatId ?? "", messageId: messageId, ownPart)
    }

    var body: some View {
        VStack(alignment: own ? .trailing : .leading, spacing: 6) {
            Group {
                if coverImported && source != nil && !opened {
                    Text(L10n.Groups.communityReviewUnchecked).font(.lexend(12))
                    Button(L10n.Groups.communityReviewContinue) { opened = true }.buttonStyle(.pressable)
                } else if let source {
                    StickerView(source: source, alt: L10n.Stickers.a11ySticker(alt: StickerCatalog.alt(sticker)), size: 144)
                } else {
                    WebPhoto(path: sticker.src, contentMode: .fit)
                        .frame(width: 144, height: 144)
                        .accessibilityLabel(L10n.Stickers.a11ySticker(alt: StickerCatalog.alt(sticker)))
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
                    Text(L10n.Stickers.addThisPack).font(.lexend(12.8, .medium)).foregroundStyle(theme.ink)
                        .padding(.horizontal, 12).frame(minHeight: 32)
                        .background(Capsule().fill(theme.surface))
                        .overlay(Capsule().strokeBorder(theme.line, lineWidth: 1))
                }
                .buttonStyle(.pressable)
                .accessibilityIdentifier("sticker-add-pack")
            }
            Menu {
                Button(role: .destructive) { reporting = true } label: {
                    Label(reported ? L10n.Stickers.reported : L10n.Stickers.reportSticker, systemImage: "flag")
                }
                .disabled(reported)
                .accessibilityIdentifier("sticker-report")
            } label: {
                Text("⋯").font(.lexend(16, .bold)).foregroundStyle(theme.ink)
                    .frame(width: 32, height: 32)
                    .background(Circle().fill(theme.surface))
                    .overlay(Circle().strokeBorder(theme.line, lineWidth: 1))
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .accessibilityLabel(L10n.Stickers.a11yMoreForSticker)
            .accessibilityIdentifier("sticker-more")
        }
    }
}
