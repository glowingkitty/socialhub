/**
 * The one share sheet (owner request, 20 Dec 2026): a bottom sheet over the blurred page with the
 * QR code of the short link, the link in a readable, typeable, copyable row, and the recent chats
 * to send it to. Spaces, events, projects, profiles and posts all share through it; Repost and
 * Quote only make sense for posts. Native twin: ShareSheet.swift.
 */
import { useEffect, useMemo, useState, type ReactNode } from "react";
import QRCode from "qrcode";
import Modal from "#lib/Modal";
import { t } from "#lib/i18n";
import type { Conversation, SharedItem } from "#lib/types";
import { displayLink, shortLinkFor, type ShortLinkKind } from "#lib/short-link";
import BottomSheet from "./BottomSheet";
import SectionHeader from "./SectionHeader";
import Glyph, { type ProfileGlyph } from "./ProfileGlyphs";
import ShareActions from "./ShareActions";
import ShareRecipients from "./ShareRecipients";
import "./SectionHeader.css";
import "./PostShare.css";
import "./ShareSheet.css";

/** The short link of an item, made as the sheet opens. `kind` undefined: nothing to make. */
export function useShortLink(kind: ShortLinkKind | undefined, id: string) {
  const key = kind ? `${kind}:${id}` : "";
  const [state, setState] = useState<{ key: string; url?: string; failed?: boolean }>({ key: "" });
  const [attempt, setAttempt] = useState(0);
  useEffect(() => {
    if (!kind) return;
    let live = true;
    shortLinkFor(kind, id).then(
      (url) => { if (live) setState({ key, url }); },
      () => { if (live) setState({ key, failed: true }); },
    );
    return () => { live = false; };
  }, [key, attempt]);
  const current = state.key === key ? state : { key };
  return { url: current.url, failed: !!current.failed, retry: () => { setState({ key: "" }); setAttempt((n) => n + 1); } };
}

/** The QR code of a link as one SVG path (the same modules everywhere it is shown). */
function useQr(url: string) {
  const qr = useMemo(() => QRCode.create(url, { errorCorrectionLevel: "M" }).modules, [url]);
  const dimension = qr.size + 8;
  const path = useMemo(() => Array.from(qr.data, (filled, index) => filled
    ? `M${index % qr.size + 4} ${Math.floor(index / qr.size) + 4}h1v1h-1z` : "").join(""), [qr]);
  return (
    <svg aria-hidden="true" viewBox={`0 0 ${dimension} ${dimension}`} shapeRendering="crispEdges">
      <rect width={dimension} height={dimension} fill="#fff" />
      <path d={path} fill="#000" />
    </svg>
  );
}

interface LinkProps {
  /** The full link: encoded in the QR code, copied and shared. Shown without its scheme. */
  url: string;
  linkLabel: string;
  qrLabel?: string;
  /** Shown in the system share sheet where the browser has one. */
  shareTitle?: string;
  /** The QR code beside the link (the inline post drawer) instead of above it (the sheet). */
  side?: boolean;
}

/** QR code, the readable link and Copy (and the system share sheet where there is one). */
export function ShareLinkBlock({ url, linkLabel, qrLabel = t("sharing.qrFor"), shareTitle, side }: LinkProps) {
  const [status, setStatus] = useState("");
  const [expanded, setExpanded] = useState(false);
  const code = useQr(url);
  const shareData = shareTitle ? { title: shareTitle, url } : { url };
  const canShare = typeof navigator.share === "function" && (navigator.canShare?.(shareData) ?? true);
  async function copy() {
    try {
      await navigator.clipboard.writeText(url);
      setStatus("copied");
    } catch {
      setStatus(t("posts.copyError"));
    }
  }
  return (
    <div className={side ? "post-share-link-and-qr" : "share-sheet-link-block"}>
      <button type="button" className="post-share-qr" aria-label={qrLabel} aria-haspopup="dialog" onClick={() => setExpanded(true)}>{code}</button>
      <div className="post-share-link">
        <input aria-label={linkLabel} value={displayLink(url)} readOnly spellCheck={false} autoCapitalize="off"
          onFocus={(event) => event.currentTarget.select()} />
        <button type="button" onClick={() => void copy()}>{t(status === "copied" ? "posts.copied" : "posts.copy")}</button>
        {canShare && <button type="button" onClick={() => {
          void navigator.share(shareData).catch((error: DOMException) => {
            if (error.name !== "AbortError") setStatus(t("posts.shareOpenError"));
          });
        }}>{t("posts.shareVia")}</button>}
      </div>
      <span className={status === "copied" ? "sr-only" : "post-share-status"} role="status">{status === "copied" ? t("posts.copied") : status}</span>
      {expanded && <Modal className="post-qr-fullscreen" aria-label={qrLabel} onClose={() => setExpanded(false)}>
        <button type="button" aria-label={t("common.close")} onClick={() => setExpanded(false)}>{code}</button>
      </Modal>}
    </div>
  );
}

export interface ShareSheetProps {
  heading: string;
  onClose: () => void;
  /** The link to show; undefined while it is being made (or when this item has no link to share). */
  url?: string;
  linkLabel: string;
  qrLabel?: string;
  /** The short link is being made. */
  pending?: boolean;
  /** The short link could not be made. */
  failed?: boolean;
  onRetry?: () => void;
  /** The link sent in a chat message (a gathering's long link keeps its card in the chat). */
  recipientLink?: string;
  chats?: Conversation[];
  shared?: SharedItem;
  /** Repost and Quote: posts only. */
  postActions?: boolean;
  /** A note instead of the link (a private item: only chats). */
  note?: ReactNode;
  glyph?: ProfileGlyph;
  children?: ReactNode;
}

export default function ShareSheet({ heading, onClose, url, linkLabel, qrLabel, pending, failed, onRetry, recipientLink, chats = [], shared, postActions, note, glyph = "share", children }: ShareSheetProps) {
  return (
    <BottomSheet className="share-sheet" data-component="ShareSheet" onClose={onClose}
      heading={<span className="share-sheet-title"><span className="section-glyph" aria-hidden="true"><Glyph name={glyph} size={22} /></span>{heading}</span>}
      aria-label={heading} closeLabel={t("events.closeSharing")}>
      <section className="post-share share-sheet-body" aria-label={heading}>
        {url || pending || failed ? <SectionHeader glyph="qr" level={3}>{t("sharing.linkHeading")}</SectionHeader> : null}
        {url ? <>
          <p className="post-share-note">{t("sharing.scanOrType")}</p>
          <ShareLinkBlock url={url} linkLabel={linkLabel} qrLabel={qrLabel} shareTitle={heading} />
        </> : failed ? <>
          <p role="alert">{t("sharing.shortLinkError")}</p>
          {onRetry && <button type="button" className="button" onClick={onRetry}>{t("common.retry")}</button>}
        </> : pending ? <p className="post-share-note" role="status">{t("sharing.makingShortLink")}</p> : null}
        {note ? <p className="post-share-note">{note}</p> : null}
        {children}
        {postActions && <ShareActions link={recipientLink ?? url ?? ""} />}
        {chats.length > 0 && <>
          <SectionHeader glyph="send" level={3}>{t("sharing.recent")}</SectionHeader>
          <ShareRecipients chats={chats} link={recipientLink ?? url ?? ""} shared={shared} hideHeading />
        </>}
      </section>
    </BottomSheet>
  );
}
