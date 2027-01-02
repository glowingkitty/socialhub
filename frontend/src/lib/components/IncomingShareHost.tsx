import { loadPlanLimits, sendsFilesAsGuest } from "#lib/plan-limits";
import { useEffect, useMemo, useRef, useState } from "react";
import { chatActivity } from "#lib/chat-actions";
import { groupAvatar } from "#lib/group-chats";
import { demo, notify } from "#lib/demo";
import { t } from "#lib/i18n";
import { useGuestAccount } from "#lib/backend/guest";
import { backend } from "#lib/backend";
import { REAL_BACKEND } from "#lib/backend/mode";
import { session } from "#lib/backend/real";
import { createShareDelivery, deliverToChats } from "#lib/share-delivery";
import { usePage } from "#lib/router";
import { useStore } from "#lib/store";
import { needsUpgrade } from "#lib/upgrade";
import {
  composedText, isEmptyShare, shareTargets, takeCachedShare, type IncomingShare,
} from "#lib/share-intake";
import BottomSheet from "./BottomSheet";
import EventComposer from "./EventComposer";
import PostComposer from "./PostComposer";
import ShareIncomingSheet from "./ShareIncomingSheet";

/** One read per share id (React may run the effect twice; the cache entry is removed on read). */
const reads = new Map<string, Promise<IncomingShare | undefined>>();

/**
 * Opens what another app shared to the installed web app (`/?share=<id>`, written by the
 * service worker's share target; docs/specs/share-extension.md) in the share sheet, then sends it
 * to a chat or opens the post or event composer prefilled. Apple: the Share Extension and
 * apple/SocialHub/Sources/Features/Share/AppModel+Share.swift.
 */
export default function IncomingShareHost() {
  useStore();
  const guest = !!useGuestAccount();
  const page = usePage();
  const id = page.url.searchParams.get("share");
  const accountReady = !REAL_BACKEND || session.phase === "signed_in" || session.phase === "guest" || session.phase === "signed_out";
  const [share, setShare] = useState<IncomingShare>();
  const [step, setStep] = useState<"choose" | "post" | "event">("choose");

  useEffect(() => {
    // AccountGate can remount its children while restoring a signed-in device. Leave
    // the queued share in the service worker cache until the account state is settled.
    if (!id || !accountReady) return;
    const url = new URL(location.href);
    url.searchParams.delete("share");
    history.replaceState(history.state, "", url);
    let read = reads.get(id);
    if (!read) {
      read = takeCachedShare(id);
      reads.set(id, read);
    }
    // Removing `?share=` re-renders this host without an id: the read still finishes (the host
    // stays mounted), so no cleanup cancels it.
    void read.then((found) => {
      if (!found) notify(t("shareIn.expired"));
      else if (isEmptyShare(found)) notify(t("shareIn.unsupported"));
      else {
        void loadPlanLimits();
        setShare(found);
        setStep("choose");
      }
    }, () => notify(t("shareIn.readFailed")));
  }, [id, accountReady]);

  // Computed on every render (cheap): a chat changes in place when its other device finishes
  // setting up (`enrolling` clears), so a memo on the list would keep it out of an open sheet.
  // Apple reads `AppModel.shareTargets` live the same way.
  // One already offered stays: right after a load it isn't known yet which chats wait for this device.
  const offered = useRef(new Set<string>());
  const targets = shareTargets(demo.conversations, { activity: chatActivity, groupPicture: groupAvatar, offered: offered.current });
  if (share) for (const target of targets) offered.current.add(target.id);
  const delivery = useMemo(() => share && createShareDelivery(share), [share]);
  if (!share || !delivery) return null;
  const close = () => { offered.current.clear(); setShare(undefined); };
  const text = composedText(share);

  if (step === "post") return (
    <BottomSheet aria-label={t("a11y.createPost")} className="share-post-sheet" onClose={close}>
      <div className="share-post-heading">
        <h2>{t("a11y.createPost")}</h2>
        <button type="button" className="close" aria-label={t("a11y.closeNewItem")} onClick={close}>×</button>
      </div>
      <PostComposer shareReference={text} sharedFiles={share.files.map(({ file }) => file)} onPublished={close} />
    </BottomSheet>
  );
  if (step === "event" && share.url) return (
    <EventComposer onClose={close} onSaved={close}
      prefill={{ externalUrl: share.url, title: share.title, description: share.text, note: t("shareIn.eventHint") }} />
  );
  return (
    <ShareIncomingSheet share={share} targets={targets} onClose={close}
      onPost={() => { if (!needsUpgrade("post")) setStep("post"); }} onEvent={() => setStep("event")}
      guest={guest} filesLocked={guest && !sendsFilesAsGuest()} onChat={async (chatIds, message, voice) => {
        const failed = await deliverToChats(chatIds, {
          find: (chatId) => demo.conversations.find(({ id }) => id === chatId),
          ready: async (chat) => await backend().chats?.ready?.(chat.id) ?? true,
          deliver: async (chat) => {
            await delivery(chat, message, voice, guest && !sendsFilesAsGuest());
            notify(t("shareIn.sentTo", { name: chat.title }));
          },
        });
        if (!failed.length) close();
        return failed;
      }} />
  );
}
