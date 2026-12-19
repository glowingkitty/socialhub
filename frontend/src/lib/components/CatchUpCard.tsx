/**
 * One catch-up suggestion at the top of Chats (docs/specs/catch-up-nudges.md): the web has no
 * local notifications, so the same on-device pick shows here. Message opens the chat, or for an
 * imported contact their messenger plus the copied invite. Native: local notifications
 * (CatchUpScheduler.swift).
 */
import { useEffect, useRef } from "react";
import { backend } from "#lib/backend";
import { applyCatchUp, catchUp, copy, inAppSuggestion, setCatchUpNever, syncCatchUp, type Candidate } from "#lib/catch-up";
import { chatMetAt } from "#lib/chat-met";
import { demo, notify } from "#lib/demo";
import { t } from "#lib/i18n";
import { copyContactInvite, DEMO_INVITE_LINK, messageTarget, openContactChat } from "#lib/invite";
import { useStore } from "#lib/store";
import "./CatchUpSettings.css";

export default function CatchUpCard({ onOpenChat }: { onOpenChat: (chatId: string) => void }) {
  useStore();
  const busy = useRef(false);
  useEffect(() => { void syncCatchUp(); }, []);
  const now = new Date();
  const pick = inAppSuggestion({ conversations: demo.conversations, people: demo.people, contacts: demo.contacts, state: catchUp.state, now, placeOf: chatMetAt });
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
