/**
 * Share a public profile (owner, 5 Dec 2026; lib/profile-share.ts): the link to the PUBLIC
 * profile, its QR code, Copy, and the system share sheet where the browser has one. Never a key,
 * private data or the in-person "we've met" QR token. Apple: `ProfileShareSheet` (share sheet via
 * ShareLink, the same QR from SocialHubKit).
 */
import { useMemo, useState } from "react";
import QRCode from "qrcode";
import Modal from "#lib/Modal";
import { t, useLanguage } from "#lib/i18n";
import { profileShareUrl } from "#lib/profile-share";
import type { Person } from "#lib/types";
import "./PostShare.css";

export default function ProfileShareSheet({ person, onClose }: { person: Person; onClose: () => void }) {
  useLanguage();
  const url = profileShareUrl(person);
  const [status, setStatus] = useState("");
  const qr = useMemo(() => QRCode.create(url, { errorCorrectionLevel: "M" }).modules, [url]);
  const dimension = qr.size + 8;
  const path = useMemo(() => Array.from(qr.data, (filled, index) => filled
    ? `M${index % qr.size + 4} ${Math.floor(index / qr.size) + 4}h1v1h-1z` : "").join(""), [qr]);
  const first = person.name.trim().split(/\s+/)[0] || person.name;
  const shareData = { title: t("profile.shareTitleOn", { name: person.name }), url };
  const canShare = typeof navigator.share === "function" && (navigator.canShare?.(shareData) ?? true);
  async function copy() {
    try {
      await navigator.clipboard.writeText(url);
      setStatus(t("common.copied"));
    } catch {
      setStatus(t("profile.copyFailedSelect"));
    }
  }
  return (
    <Modal aria-label={t("profile.shareProfileOf", { name: person.name })} onClose={onClose} className="modal post-share-modal profile-share" data-component="ProfileShareSheet">
      <section className="post-share" data-component="ProfileShareSheet">
        <h2 data-component="ProfileShareSheet">{t("profile.shareProfileOf", { name: first })}</h2>
        <p className="post-share-note" data-component="ProfileShareSheet">
          {t("profile.shareNote", { name: first })}
        </p>
        <div className="post-share-link" data-component="ProfileShareSheet">
          <input aria-label={t("profile.profileLinkLabel")} value={url} readOnly onFocus={(event) => event.currentTarget.select()} />
          <button type="button" onClick={() => void copy()}>{status === t("common.copied") ? t("common.copied") : t("common.copy")}</button>
          {canShare && <button type="button" onClick={() => {
            void navigator.share(shareData).catch((error: DOMException) => {
              if (error.name !== "AbortError") setStatus(t("profile.shareFailed"));
            });
          }}>{t("profile.shareVia")}</button>}
        </div>
        <span className={status === t("common.copied") ? "sr-only" : "post-share-status"} role="status">{status}</span>
        <svg className="post-share-qr" role="img" aria-label={t("profile.a11yQrFor", { name: first })} viewBox={`0 0 ${dimension} ${dimension}`} shapeRendering="crispEdges">
          <rect width={dimension} height={dimension} fill="#fff" />
          <path d={path} fill="#000" />
        </svg>
        <button type="button" className="button outline" onClick={onClose} data-component="ProfileShareSheet">{t("common.done")}</button>
      </section>
    </Modal>
  );
}
