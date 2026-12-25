/**
 * One catch-up suggestion at the top of Chats (docs/specs/catch-up-nudges.md): the web has no
 * local notifications, so the same on-device pick shows here. Message opens the chat, or for an
 * imported contact their messenger plus the copied invite. Native: local notifications
 * (CatchUpScheduler.swift).
 */
import { useEffect, useRef, useState } from "react";
import { REFINED } from "#lib/refined";
import { avatarSrc } from "#lib/media";
import { photoUrl } from "#lib/photo-store";
import ActionsMenu from "./ActionsMenu";
import Lucide from "./Lucide";
import RoundButton from "./RoundButton";
import SectionHeader from "./SectionHeader";
import { backend } from "#lib/backend";
import { ago, applyCatchUp, catchUp, copy, inAppSuggestion, setCatchUpNever, syncCatchUp, type Candidate } from "#lib/catch-up";
import { chatMetAt } from "#lib/chat-met";
import { demo, notify } from "#lib/demo";
import { t } from "#lib/i18n";
import { copyContactInvite, DEMO_INVITE_LINK, messageTarget, openContactChat } from "#lib/invite";
import type { Conversation } from "#lib/types";
import { useStore } from "#lib/store";
import "./CatchUpSettings.css";

export default function CatchUpCard({ onOpenChat, skip }: {
  onOpenChat: (chatId: string) => void;
  /** Chats the list already asks about ("Your turn"): never suggested a second time. */
  skip?: Conversation[];
}) {
  useStore();
  const busy = useRef(false);
  const [menu, setMenu] = useState<{ x: number; y: number; opener: HTMLElement } | null>(null);
  useEffect(() => { void syncCatchUp(); }, []);
  const now = new Date();
  const pick = inAppSuggestion({ conversations: skip?.length ? demo.conversations.filter((chat) => !skip.includes(chat)) : demo.conversations, people: demo.people, contacts: demo.contacts, state: catchUp.state, now, placeOf: chatMetAt });
  const photo = photoUrl(demo.contacts.find(({ id }) => id === pick?.contactId)?.photoId);
  if (!pick) return null;
  const words = copy(pick, now);

  function message(item: Candidate) {
    applyCatchUp("message", item.key);
    if (item.chatId) { onOpenChat(item.chatId); return; }
    const contact = demo.contacts.find(({ id }) => id === item.contactId);
    const target = contact && messageTarget(contact);
    if (!contact || !target || busy.current) return;
    busy.current = true;
    const text = (backend().invites?.contactLink?.(contact.id) ?? Promise.resolve(DEMO_INVITE_LINK)).then((link) => `${t("invites.messageNoName")} ${link}`);
    void Promise.allSettled([copyContactInvite(text), text]).then(([copied, prepared]) => {
      notify(prepared.status === "rejected" ? t("invites.linkFailed") : copied.status === "fulfilled" ? t("invites.copied") : t("invites.copyFailed"));
      openContactChat(target.href);
    }).finally(() => { busy.current = false; });
  }

  if (REFINED) {
    const person = demo.people.find(({ id }) => id === pick.personId);
    const since = pick.since ? ago(pick.since, now) : "";
    const picture = photo || avatarSrc(person ?? { id: pick.contactId ?? pick.key, name: pick.name, avatar: "" });
    return <section className="chat-section catch-up" aria-label={t("chats.catchUpHeading")} data-component="CatchUpCard" data-testid="catch-up-card">
      <div className="catch-up-heading">
        <SectionHeader icon="hand" level={2}>{t("chats.catchUpHeading")}</SectionHeader>
        <RoundButton icon="ellipsis" label={t("chats.a11yCatchUpMore", { name: pick.name })} className="catch-up-more" aria-haspopup="menu" aria-expanded={!!menu}
          onClick={(event) => {
            const box = event.currentTarget.getBoundingClientRect();
            setMenu({ x: box.right, y: box.bottom + 6, opener: event.currentTarget });
          }} />
      </div>
      <div className="chat-items">
        <div className="catch-up-row">
          <img src={picture} alt="" />
          <span className="catch-up-text"><strong>{pick.name}</strong>
            <small>{since ? since.charAt(0).toLocaleUpperCase() + since.slice(1) : words.body}</small></span>
          <button type="button" className="say-hi" onClick={() => message(pick)}><Lucide name="hand" size={18} />{t("chats.sayHi")}</button>
        </div>
      </div>
      {menu ? <ActionsMenu label={t("chats.a11yCatchUpMore", { name: pick.name })} anchor={menu} opener={menu.opener} onClose={() => setMenu(null)} actions={[
        { id: "inTouch", label: t("notifications.catchUpActionInTouch"), icon: "yes", run: () => applyCatchUp("inTouch", pick.key) },
        { id: "notNow", label: t("notifications.catchUpActionNotNow"), icon: "remind", run: () => applyCatchUp("notNow", pick.key) },
        { id: "never", label: t("notifications.catchUpStopName", { name: pick.name.split(" ")[0] }), icon: "no", run: () => setCatchUpNever(pick.key, true) },
      ]} /> : null}
    </section>;
  }

  return (
    <section className="catch-up-card" aria-label={t("notifications.catchUpSuggestionTitle")} data-component="CatchUpCard" data-testid="catch-up-card">
      <h3>{words.title}</h3>
      <p>{words.body}</p>
      <div className="actions">
        <button type="button" className="button primary" onClick={() => message(pick)}>{t("notifications.catchUpActionMessage")}</button>
        <button type="button" className="button outline" onClick={() => applyCatchUp("inTouch", pick.key)}>{t("notifications.catchUpActionInTouch")}</button>
        <button type="button" className="button outline" onClick={() => applyCatchUp("notNow", pick.key)}>{t("notifications.catchUpActionNotNow")}</button>
        <button type="button" className="button outline" onClick={() => setCatchUpNever(pick.key, true)}>{t("notifications.catchUpStopName", { name: pick.name.split(" ")[0] })}</button>
      </div>
    </section>
  );
}
