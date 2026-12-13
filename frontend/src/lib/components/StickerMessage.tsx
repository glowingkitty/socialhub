import ActionsMenu from "./ActionsMenu";
import { useRef, useState } from "react";
import "./StickerMessage.css";
import { backend } from "#lib/backend";
import { stickerSrc } from "#lib/media";
import { messageStickerSource } from "#lib/sticker-library";
import { stickerAltText } from "#lib/stickers";
import { t } from "#lib/i18n";
import type { MessageSticker } from "#lib/types";
import type { ReportReason } from "#lib/backend/types";
import StickerView from "./StickerView";
import StickerPacksDialog from "./StickerPacksDialog";
import ReportDialog from "./ReportDialog";

interface Props {
  sticker: MessageSticker;
  messageId: string;
  /** The chat it is in (decrypting a received own sticker, reports). */
  chatId?: string;
  /** Sent by this person: no report, no "Add this pack". */
  own: boolean;
  coverImported?: boolean;
}

async function base64(url: string) {
  const bytes = new Uint8Array(await (await fetch(url)).arrayBuffer());
  let text = "";
  for (let i = 0; i < bytes.length; i += 0x8000) text += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  return btoa(text);
}

/**
 * A sticker message: built-in stickers from the app's packs, own-pack stickers from the message's
 * own (encrypted) artwork. Received stickers offer "Add this pack" when the sender shared the
 * pack's link, and Report, which sends the decrypted still frame along (docs/specs/stickers.md).
 */
export default function StickerMessage({ sticker, messageId, chatId, own, coverImported }: Props) {
  const more = useRef<HTMLButtonElement>(null);
  const [menu, setMenu] = useState<{ x: number; y: number } | null>(null);
  const [dialog, setDialog] = useState<"" | "report" | "pack">("");
  const [reported, setReported] = useState(false);
  const [opened, setOpened] = useState(false);
  const source = sticker.own && chatId ? messageStickerSource(chatId, messageId, sticker.own) : null;
  const report = backend().posts?.report;

  async function send(reason: ReportReason, note: string) {
    const images: string[] = [];
    if (source) {
      const part = source.hasStill ? "still" : ["webp", "png"].includes(source.format) ? "main" : null;
      if (part) images.push(await base64(await source.url(part)).catch(() => ""));
    }
    // The report's text for moderators stays English (i18n-ignore).
    await report!({ kind: "message", id: messageId, reason, note, text: `Sticker: ${sticker.alt}`, chatId, images: images.filter(Boolean) }); // i18n-ignore
    setReported(true);
  }

  const alt = t("stickers.a11ySticker", { alt: stickerAltText(sticker) });
  return (
    <div className="sticker-message" data-component="StickerMessage">
      {coverImported && source && !opened ? (
        <div>
          <p>{t("groups.communityReviewUnchecked")}</p>
          <button type="button" className="button outline" onClick={() => setOpened(true)}>{t("groups.communityReviewContinue")}</button>
        </div>
      ) : source ? (
        <StickerView source={source} alt={alt} size={144} />
      ) : (
        <img className="sticker-image" src={stickerSrc(sticker)} alt={alt} width="144" height="144" decoding="async" data-component="StickerMessage" />
      )}
      {!own ? (
        <div className="sticker-message-actions" data-component="StickerMessage">
          {sticker.own?.pack ? (
            <button type="button" className="sticker-add-pack" onClick={() => setDialog("pack")} data-component="StickerMessage">
              {t("stickers.addThisPack")}
            </button>
          ) : null}
          {report ? (
            <span className="sticker-more" data-component="StickerMessage">
              <button ref={more} type="button" className="sticker-more-toggle" aria-label={t("stickers.a11yMoreForSticker")}
                aria-haspopup="menu" aria-expanded={!!menu} data-component="StickerMessage" onClick={(event) => {
                  const rect = event.currentTarget.getBoundingClientRect();
                  setMenu({ x: rect.right, y: rect.bottom + 6 });
                }}>⋯</button>
              {menu && <ActionsMenu label={t("stickers.a11yMoreForSticker")} anchor={menu} opener={more.current}
                onClose={() => setMenu(null)} actions={[
                  { id: "report", icon: "report", label: t(reported ? "stickers.reported" : "stickers.reportSticker"),
                    danger: true, disabled: reported, run: () => setDialog("report") },
                ]} />}
            </span>
          ) : null}
        </div>
      ) : null}
      {dialog === "report" ? <ReportDialog kind="message" noun="sticker" encrypted onSend={send} onClose={() => setDialog("")} /> : null}
      {dialog === "pack" && sticker.own?.pack ? <StickerPacksDialog importLink={sticker.own.pack.link} onClose={() => setDialog("")} /> : null}
    </div>
  );
}
