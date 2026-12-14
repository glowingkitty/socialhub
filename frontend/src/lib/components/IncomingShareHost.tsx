import { useEffect, useMemo, useState } from "react";
import { chatActivity } from "#lib/chat-actions";
import { groupAvatar } from "#lib/group-chats";
import { demo, notify } from "#lib/demo";
import { t } from "#lib/i18n";
import { openPanel } from "#lib/panels";
import { usePage } from "#lib/router";
import { useStore } from "#lib/store";
import {
  chatShareParts, composedText, isEmptyShare, queueChatShare, shareTargets, takeCachedShare, type IncomingShare,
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
  const page = usePage();
  const id = page.url.searchParams.get("share");
  const [share, setShare] = useState<IncomingShare>();
  const [step, setStep] = useState<"choose" | "post" | "event">("choose");

  useEffect(() => {
    if (!id) return;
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
        setShare(found);
        setStep("choose");
      }
    }, () => notify(t("shareIn.readFailed")));
  }, [id]);

  const targets = useMemo(() => shareTargets(demo.conversations, { activity: chatActivity, groupPicture: groupAvatar }), [share, demo.conversations]);
  if (!share) return null;
  const close = () => setShare(undefined);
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
      onPost={() => setStep("post")} onEvent={() => setStep("event")}
      onChat={(chatId, message, voice) => {
        const files = share.files.map(({ file }) => file);
        const parts = chatShareParts(share, message, files.length > 0);
        queueChatShare({ chatId, text: parts.text, files, link: parts.link, voice });
        close();
        void openPanel({ kind: "chat", id: chatId });
      }} />
  );
}
