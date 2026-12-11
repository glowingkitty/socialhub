import { createPortal } from "react-dom";
import { useState } from "react";
import { demo, personById } from "#lib/demo";
import { useGuestAccount } from "#lib/backend/guest";
import Modal from "#lib/Modal";
import { shareRecipients } from "#lib/share-recipients";
import type { ItemAudience } from "#lib/types";
import Icon from "./Icon";
import ShareActions from "./ShareActions";
import ShareRecipients from "./ShareRecipients";
import "./PostShare.css";

export default function GatheringShare({ kind, id, audience = "public", authorId, own = false }:
  { kind: "event" | "project" | "space"; id: string; audience?: ItemAudience; authorId?: string; own?: boolean }) {
  const [open, setOpen] = useState(false);
  const guest = useGuestAccount();
  const link = new URL("/", location.origin);
  link.searchParams.set("panel", `${kind}:${id}`);
  if (kind !== "project") link.hash = `${kind}s`;
  const chats = open && !guest ? shareRecipients(demo.conversations, demo.people, audience, authorId ? personById(authorId) : undefined, own) : [];
  return <>
    <button className="button outline" type="button" onClick={() => setOpen(true)}>
      <Icon name="share" width={18} height={18} /> Share
    </button>
    {open && createPortal(<Modal aria-label={`Share ${kind}`} className="modal share-modal" onClose={() => setOpen(false)}>
      <section className="post-share">
        <h3>Share {kind}</h3>
        <button className="share-modal-close button" type="button" onClick={() => setOpen(false)} aria-label="Close sharing">×</button>
        {audience === "public" && <div className="post-share-link">
          <input aria-label={`${kind} link`} readOnly value={link.href} onFocus={(event) => event.currentTarget.select()} />
        </div>}
        {audience === "public" && !guest && <ShareActions link={link.href} />}
        {chats.length ? <ShareRecipients chats={chats} link={link.href} />
          : audience === "met" && !own ? <p className="post-share-note">Only people you and the author have both met can receive this in chat.</p>
          : audience !== "public" ? <p className="post-share-note">No recent chats are eligible for this audience.</p> : null}
      </section>
    </Modal>, document.body)}
  </>;
}
