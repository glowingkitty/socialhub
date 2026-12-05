/**
 * Share a public profile (owner, 5 Dec 2026; lib/profile-share.ts): the link to the PUBLIC
 * profile, its QR code, Copy, and the system share sheet where the browser has one. Never a key,
 * private data or the in-person "we've met" QR token. Apple: `ProfileShareSheet` (share sheet via
 * ShareLink, the same QR from SocialHubKit).
 */
import { useMemo, useState } from "react";
import QRCode from "qrcode";
import Modal from "#lib/Modal";
import { profileShareUrl } from "#lib/profile-share";
import type { Person } from "#lib/types";
import "./PostShare.css";

export default function ProfileShareSheet({ person, onClose }: { person: Person; onClose: () => void }) {
  const url = profileShareUrl(person);
  const [status, setStatus] = useState("");
  const qr = useMemo(() => QRCode.create(url, { errorCorrectionLevel: "M" }).modules, [url]);
  const dimension = qr.size + 8;
  const path = useMemo(() => Array.from(qr.data, (filled, index) => filled
    ? `M${index % qr.size + 4} ${Math.floor(index / qr.size) + 4}h1v1h-1z` : "").join(""), [qr]);
  const first = person.name.trim().split(/\s+/)[0] || person.name;
  const shareData = { title: `${person.name} on SocialHub`, url };
  const canShare = typeof navigator.share === "function" && (navigator.canShare?.(shareData) ?? true);
  async function copy() {
    try {
      await navigator.clipboard.writeText(url);
      setStatus("Copied");
    } catch {
      setStatus("Couldn’t copy. Select the link and copy it.");
    }
  }
  return (
    <Modal aria-label={`Share ${person.name}’s profile`} onClose={onClose} className="modal post-share-modal profile-share" data-component="ProfileShareSheet">
      <section className="post-share" data-component="ProfileShareSheet">
        <h2 data-component="ProfileShareSheet">Share {first}’s profile</h2>
        <p className="post-share-note" data-component="ProfileShareSheet">
          The link opens {first}’s public profile. Anyone can see it there and send a message request if {first} allows it.
        </p>
        <div className="post-share-link" data-component="ProfileShareSheet">
          <input aria-label="Profile link" value={url} readOnly onFocus={(event) => event.currentTarget.select()} />
          <button type="button" onClick={() => void copy()}>{status === "Copied" ? "Copied" : "Copy"}</button>
          {canShare && <button type="button" onClick={() => {
            void navigator.share(shareData).catch((error: DOMException) => {
              if (error.name !== "AbortError") setStatus("Sharing didn’t work. Copy the link instead.");
            });
          }}>Share via…</button>}
        </div>
        <span className={status === "Copied" ? "sr-only" : "post-share-status"} role="status">{status}</span>
        <svg className="post-share-qr" role="img" aria-label={`QR code for ${first}’s public profile`} viewBox={`0 0 ${dimension} ${dimension}`} shapeRendering="crispEdges">
          <rect width={dimension} height={dimension} fill="#fff" />
          <path d={path} fill="#000" />
        </svg>
        <button type="button" className="button outline" onClick={onClose} data-component="ProfileShareSheet">Done</button>
      </section>
    </Modal>
  );
}
