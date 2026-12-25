import { useState } from "react";
import { demo, personById } from "#lib/demo";
import { useGuestAccount } from "#lib/backend/guest";
import { shareRecipients } from "#lib/share-recipients";
import { gatheringShared } from "#lib/shared-items";
import { longLinkFor } from "#lib/short-link";
import type { ItemAudience } from "#lib/types";
import { REFINED } from "#lib/refined";
import GatheringAction from "./GatheringAction";
import RoundButton from "./RoundButton";
import Icon from "./Icon";
import ShareSheet, { useShortLink } from "./ShareSheet";
import { t } from "#lib/i18n";
import type { PlainKey } from "#lib/gatherings";

const SHARE_TITLE: Record<"event" | "project" | "space", PlainKey> = { event: "events.shareEvent", project: "events.shareProject", space: "events.shareSpace" };
const SHARE_LINK: Record<"event" | "project" | "space", PlainKey> = { event: "events.eventLink", project: "events.projectLink", space: "events.spaceLink" };

/** Share a space, event or project: the shared bottom sheet (ShareSheet) with its short link. */
export default function GatheringShare({ kind, id, audience = "public", authorId, own = false, round = false }:
  { kind: "event" | "project" | "space"; id: string; audience?: ItemAudience; authorId?: string; own?: boolean; round?: boolean }) {
  const [open, setOpen] = useState(false);
  return <>
    {round && REFINED ? <RoundButton icon="share-2" label={t("common.share")} tone="soft" size={60} iconSize={26} onClick={() => setOpen(true)} /> : round ? <GatheringAction icon="share" label={t("common.share")} onClick={() => setOpen(true)} /> :
    <button className="button outline" type="button" onClick={() => setOpen(true)}>
      <Icon name="share" width={18} height={18} /> {t("common.share")}
    </button>}
    {open && <GatheringShareSheet kind={kind} id={id} audience={audience} authorId={authorId} own={own} onClose={() => setOpen(false)} />}
  </>;
}

export function GatheringShareSheet({ kind, id, audience, authorId, own, onClose }:
  { kind: "event" | "project" | "space"; id: string; audience: ItemAudience; authorId?: string; own: boolean; onClose: () => void }) {
  const guest = useGuestAccount();
  const long = longLinkFor(kind, id).href;
  // Projects have no short link kind yet: their link stays the long one.
  const short = useShortLink(kind === "project" || audience !== "public" ? undefined : kind, id);
  const chats = !guest ? shareRecipients(demo.conversations, demo.people, audience, authorId ? personById(authorId) : undefined, own) : [];
  const publicLink = audience === "public";
  const url = !publicLink ? undefined : kind === "project" ? long : short.url;
  return <ShareSheet heading={t(SHARE_TITLE[kind])} onClose={onClose} linkLabel={t(SHARE_LINK[kind])}
    url={url} pending={publicLink && !url && !short.failed} failed={publicLink && kind !== "project" && short.failed} onRetry={short.retry}
    recipientLink={long} chats={chats} shared={gatheringShared(kind, id)}
    note={chats.length ? undefined : audience === "met" && !own ? t("events.shareMetOnly") : audience !== "public" ? t("events.shareNoChats") : undefined} />;
}
