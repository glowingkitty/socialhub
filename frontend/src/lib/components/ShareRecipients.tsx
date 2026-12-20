import { useState } from "react";
import { backend } from "#lib/backend";
import { demo, personById, saveDemo } from "#lib/demo";
import { appendFixtureMessage } from "#lib/fixture-messages";
import { avatarSrc } from "#lib/media";
import type { Conversation, SharedItem } from "#lib/types";
import { t } from "#lib/i18n";
import { formatList } from "#lib/i18n/format";
import Icon from "./Icon";

/** `shared`: the post, event, space or project, sent with its link inside the encrypted message. */
export default function ShareRecipients({ chats, link, shared, hideHeading }: { chats: Conversation[]; link: string; shared?: SharedItem; hideHeading?: boolean }) {
  const [selected, setSelected] = useState<string[]>([]);
  const [busy, setBusy] = useState(false);
  const [status, setStatus] = useState("");
  const recipients = chats.filter(({ id }) => selected.includes(id));

  async function send() {
    if (busy || !recipients.length) return;
    setBusy(true);
    setStatus("");
    const live = backend().chats;
    const results = await Promise.allSettled(recipients.map(async (chat) => {
      if (live) await live.send(chat.id, link, undefined, undefined, undefined, undefined, undefined, undefined, undefined, shared);
      else appendFixtureMessage(chat, link, undefined, undefined, undefined, undefined, undefined, shared);
    }));
    if (!live) saveDemo();
    const failed = recipients.filter((_, index) => results[index].status === "rejected");
    setSelected(failed.map(({ id }) => id));
    setStatus(failed.length ? t("sharing.sendFailed", { names: failed.map(({ title }) => title).join(", ") })
      : t("sharing.sentTo", { names: formatList(recipients.map(({ title }) => title)) }));
    setBusy(false);
  }

  return <>
    {!hideHeading && <h4>{t("sharing.recent")}</h4>}
    <div className="post-share-recipients" role="group" aria-label={t("sharing.recent")}>
      {chats.map((chat) => {
        const group = !!chat.group || chat.personIds.length > 1;
        const checked = selected.includes(chat.id);
        return (
          <button type="button" key={chat.id} data-chat-id={chat.id} data-group={group || undefined}
            aria-pressed={checked} aria-label={group ? t("sharing.groupLabel", { title: chat.title }) : chat.title} disabled={busy}
            onClick={() => {
              setStatus("");
              setSelected((ids) => checked ? ids.filter((id) => id !== chat.id) : [...ids, chat.id]);
            }}>
            <span className="post-share-avatar">
              {group ? <Icon name="people" width={26} height={26} /> : <img src={avatarSrc(personById(chat.personIds[0]))} alt="" />}
              {checked && <b aria-hidden="true">✓</b>}
            </span>
            <span>{chat.title}</span>
          </button>
        );
      })}
    </div>
    <div className="post-share-send">
      <span role="status">{status}</span>
      <button type="button" disabled={busy || !recipients.length} onClick={() => void send()}>{busy ? t("sharing.sending") : t("common.send")}</button>
    </div>
  </>;
}
