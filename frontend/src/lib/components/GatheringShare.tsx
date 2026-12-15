import { createPortal } from "react-dom";
import { useState } from "react";
import { demo, personById } from "#lib/demo";
import { useGuestAccount } from "#lib/backend/guest";
import Modal from "#lib/Modal";
import { shareRecipients } from "#lib/share-recipients";
import { gatheringShared } from "#lib/shared-items";
import type { ItemAudience } from "#lib/types";
import GatheringAction from "./GatheringAction";
import Icon from "./Icon";
import ShareActions from "./ShareActions";
import ShareRecipients from "./ShareRecipients";
import "./PostShare.css";
import { t } from "#lib/i18n";
import type { PlainKey } from "#lib/gatherings";

const SHARE_TITLE: Record<"event" | "project" | "space", PlainKey> = { event: "events.shareEvent", project: "events.shareProject", space: "events.shareSpace" };
const SHARE_LINK: Record<"event" | "project" | "space", PlainKey> = { event: "events.eventLink", project: "events.projectLink", space: "events.spaceLink" };

export default function GatheringShare({ kind, id, audience = "public", authorId, own = false, round = false }:
  { kind: "event" | "project" | "space"; id: string; audience?: ItemAudience; authorId?: string; own?: boolean; round?: boolean }) {
  const [open, setOpen] = useState(false);
  const guest = useGuestAccount();
  const link = new URL("/", location.origin);
  link.searchParams.set("panel", `${kind}:${id}`);
  if (kind !== "project") link.hash = `${kind}s`;
  const chats = open && !guest ? shareRecipients(demo.conversations, demo.people, audience, authorId ? personById(authorId) : undefined, own) : [];
  return <>
    {round ? <GatheringAction icon="share" label={t("common.share")} onClick={() => setOpen(true)} /> :
    <button className="button outline" type="button" onClick={() => setOpen(true)}>
      <Icon name="share" width={18} height={18} /> {t("common.share")}
    </button>}
    {open && createPortal(<Modal aria-label={t(SHARE_TITLE[kind])} className="modal share-modal" onClose={() => setOpen(false)}>
      <section className="post-share">
        <h3>{t(SHARE_TITLE[kind])}</h3>
        <button className="share-modal-close button" type="button" onClick={() => setOpen(false)} aria-label={t("events.closeSharing")}>×</button>
        {audience === "public" && <div className="post-share-link">
          <input aria-label={t(SHARE_LINK[kind])} readOnly value={link.href} onFocus={(event) => event.currentTarget.select()} />
        </div>}
        {audience === "public" && !guest && <ShareActions link={link.href} />}
        {chats.length ? <ShareRecipients chats={chats} link={link.href} shared={gatheringShared(kind, id)} />
          : audience === "met" && !own ? <p className="post-share-note">{t("events.shareMetOnly")}</p>
          : audience !== "public" ? <p className="post-share-note">{t("events.shareNoChats")}</p> : null}
      </section>
    </Modal>, document.body)}
  </>;
}
