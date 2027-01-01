import { useEffect, useRef, useState } from "react";
import { backend } from "#lib/backend";
import type { ItemNotice } from "#lib/backend/types";
import { demo } from "#lib/demo";
import { showRequests } from "#lib/host-requests";
import { useStore } from "#lib/store";
import { NOTICE_TEXT } from "#lib/gatherings";
import "./EventDetailParts.css";
import { t } from "#lib/i18n";

interface Props {
  onOpen: (eventId: string) => void;
  /** Previews: these notices instead of the backend's. */
  preview?: ItemNotice[];
}

/** In-app banners: you were invited, an event you answered changed or was cancelled. */
export default function ItemNotices({ onOpen, preview }: Props) {
  useStore();
  const [notices, setNotices] = useState<ItemNotice[]>(preview ?? []);
  const dismissed = useRef(new Set<string>());
  useEffect(() => {
    if (preview) return;
    let live = true;
    // Only a real change re-renders the page (no extra pass for an empty or unchanged list).
    const load = () => void backend().events?.notices().then((list) => {
      const unseen = list.filter((n) => !n.seen && !!NOTICE_TEXT[n.kind] && !dismissed.current.has(n.id));
      if (!live) return;
      setNotices((current) => (unseen.length && unseen.map((n) => n.id).join() !== current.map((n) => n.id).join() ? unseen : current));
    }).catch(() => {});
    load();
    // New invitations and changes also arrive while the page stays open.
    const timer = setInterval(load, 30_000);
    return () => { live = false; clearInterval(timer); };
  }, [preview]);
  if (!notices.length) return null;
  const dismiss = (ids: string[]) => {
    for (const id of ids) dismissed.current.add(id);
    setNotices((list) => list.filter((n) => !ids.includes(n.id)));
    if (!preview) void backend().events?.seen(ids).catch(() => {});
  };
  return (
    <ul className="item-notices" aria-label={t("posts.itemNoticesLabel")} data-component="ItemNotices">
      {notices.slice(0, 3).map((notice) => {
        const event = demo.events.find((e) => e.id === notice.postId);
        const title = event?.title ?? notice.title ?? t("posts.itemNoticeEvent");
        return (
          <li key={notice.id} className="item-notice" data-kind={notice.kind} role="status">
            <p>{NOTICE_TEXT[notice.kind](title, notice.count)}</p>
            {event && notice.kind !== "cancelled" ? (
              <button className="button outline" onClick={() => { dismiss([notice.id]); onOpen(event.id); if (notice.kind === "rush" || notice.kind === "signup") showRequests(event.id); }}>{t("posts.itemNoticeView")}</button>
            ) : null}
            <button className="button" aria-label={t("posts.a11yDismissNotice", { text: NOTICE_TEXT[notice.kind](title, notice.count) })} onClick={() => dismiss([notice.id])}>×</button>
          </li>
        );
      })}
    </ul>
  );
}
