/**
 * Opening a group invite link (docs/specs/group-invite-links.md): the group's chat, blurred,
 * behind a sheet that slides up with the group's photo, name and member count and "Join group".
 * Without a name yet, the same sheet asks for it and for the Terms of Use and Privacy Policy
 * (as when scanning a code). Joining needs no account; a member's device adds this device to
 * the end-to-end encrypted group, then the sheet slides away and the chat opens.
 * Apple: `GroupJoinSheet.swift`.
 */
import { useEffect, useRef, useState } from "react";
import Modal from "#lib/Modal";
import { friendlyError } from "#lib/backend/errors";
import { groups } from "#lib/group-chats";
import { clearGroupInvite, groupInvite, inviteProblem, type GroupInvitePreview } from "#lib/group-invite";
import { acceptLocalProfile, hasLocalProfile, localProfile } from "#lib/local-profile";
import { reducedMotion } from "#lib/motion";
import { sectionHref } from "#lib/navigation";
import { goto } from "#lib/router";
import { useStore } from "#lib/store";
import { avatarPlaceholder } from "#lib/media";
import GroupJoinPanel, { type JoinStage } from "./GroupJoinPanel";
import type { JoinWaiting } from "#lib/group-invite";
import "./GroupJoinSheet.css";

/** The blurred chat behind the sheet: the group's header and a few message shapes. */
function BlurredChat({ preview }: { preview: GroupInvitePreview | null }) {
  return (
    <div className="gj-backdrop" aria-hidden="true" data-component="GroupJoinSheet">
      <div className="gj-backdrop-head">
        {preview ? <img src={preview.photo || avatarPlaceholder(`group/${preview.chatId}`, preview.name)} alt="" /> : <span className="gj-dot" />}
        <strong>{preview?.name ?? ""}</strong>
      </div>
      <div className="gj-backdrop-body">
        {[62, 44, 70, 38, 55, 48].map((width, index) => (
          <span key={index} className={index % 3 === 1 ? "own" : ""} style={{ width: `${width}%` }} />
        ))}
      </div>
    </div>
  );
}

export default function GroupJoinSheet() {
  useStore();
  const link = groupInvite.link;
  const [preview, setPreview] = useState<GroupInvitePreview | null>(null);
  const [stage, setStage] = useState<JoinStage>("loading");
  const [waiting, setWaiting] = useState<JoinWaiting>("device");
  const [error, setError] = useState("");
  const [closing, setClosing] = useState(false);
  const opened = useRef<string | null>(null);
  const active = useRef<symbol | null>(null);

  function close() {
    active.current = null;
    clearGroupInvite();
    setPreview(null);
    setStage("loading");
    setError("");
    setClosing(false);
  }
  function finish() {
    if (reducedMotion()) close();
    else setClosing(true);
  }

  useEffect(() => {
    if (!link) return;
    const operation = Symbol();
    active.current = operation;
    void (async () => {
      try {
        await goto(sectionHref("chats", { preservePanel: false }));
        const found = await groups().inspectInvite(link);
        if (active.current !== operation) return;
        if (found.member) {
          // Already in the group: straight to the chat.
          opened.current = found.chatId;
          close();
          await goto(sectionHref("chats", { preservePanel: false, query: { panel: `chat:${found.chatId}` } }));
          return;
        }
        setPreview(found);
        setStage("ready");
      } catch (failure) {
        if (active.current !== operation) return;
        setError(inviteProblem(failure) ?? friendlyError(failure, "This invite link couldn’t be opened. Check your connection and try again."));
        setStage("error");
      }
    })();
    return () => {
      if (active.current === operation) active.current = null;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [link?.token, link?.key]);

  async function join(name: string) {
    if (!link) return;
    const operation = active.current;
    setError("");
    setStage("joining");
    try {
      if (!hasLocalProfile()) acceptLocalProfile(name);
      const chatId = await groups().joinInvite(link, (reason) => {
        if (active.current !== operation) return;
        setWaiting(reason);
        setStage("waiting");
      });
      if (active.current !== operation) return;
      opened.current = chatId;
      await goto(sectionHref("chats", { preservePanel: false, query: { panel: `chat:${chatId}` } }));
      finish();
    } catch (failure) {
      if (active.current !== operation) return;
      const problem = inviteProblem(failure);
      setError(problem ?? friendlyError(failure, "You couldn’t join. Try again."));
      setStage(problem ? "error" : "ready");
    }
  }

  if (!link) return null;
  return (
    <>
      <BlurredChat preview={preview} />
      <Modal className="local-profile-sheet group-join-sheet" aria-labelledby="group-join-title" animateOpening={false}
        onClose={close} data-closing={closing || undefined}
        onAnimationEnd={(event) => { if (closing && event.currentTarget === event.target) close(); }}>
        <GroupJoinPanel preview={preview} stage={stage} waiting={waiting} error={error} needsProfile={!hasLocalProfile() && !localProfile.username}
          initialName={localProfile.name} onJoin={(name) => void join(name)} onClose={close} />
      </Modal>
    </>
  );
}
