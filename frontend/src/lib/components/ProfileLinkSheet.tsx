/**
 * The bottom sheet for Message on a profile opened through its profile link, on a device without
 * an identity (docs/specs/profile-links.md). The profile stays behind it, blurred; the sheet slides
 * up like the group invite sheet. After the name and the terms, the device gets a guest identity
 * and the chat opens. Apple: `ProfileLinkSheet.swift`.
 */
import { useState } from "react";
import Modal from "#lib/Modal";
import { backend } from "#lib/backend";
import { demo } from "#lib/demo";
import { acceptLocalProfile, hasLocalProfile, localProfile } from "#lib/local-profile";
import { avatarSrc } from "#lib/media";
import { reducedMotion } from "#lib/motion";
import { sectionHref } from "#lib/navigation";
import { linkFor, profileLinkProblem, profileLinkSheet } from "#lib/profile-link";
import { goto } from "#lib/router";
import { useStore } from "#lib/store";
import ProfileLinkPanel, { type ProfileLinkStage } from "./ProfileLinkPanel";
import { t } from "#lib/i18n";
import "./GroupJoinSheet.css";

/** Start the link chat for `personId` and open it. */
export async function startLinkChat(personId: string) {
  const link = linkFor(personId);
  const links = backend().profileLinks;
  if (!link || !links) throw new Error("profile_link_unavailable");
  const chatId = await links.chat(personId, link);
  await goto(sectionHref("chats", { preservePanel: false, query: { panel: `chat:${chatId}` } }));
  return chatId;
}

export default function ProfileLinkSheet() {
  useStore();
  const personId = profileLinkSheet.personId;
  const [stage, setStage] = useState<ProfileLinkStage>("ready");
  const [error, setError] = useState("");
  const [closing, setClosing] = useState(false);
  if (!personId) return null;
  const person = demo.people.find(({ id }) => id === personId);
  const name = person?.name.split(" ")[0] || t("profile.linkSheetNameFallback");

  function close() {
    profileLinkSheet.personId = "";
    setStage("ready");
    setError("");
    setClosing(false);
  }
  async function start(own: string) {
    setError("");
    setStage("starting");
    try {
      if (!hasLocalProfile()) acceptLocalProfile(own);
      await startLinkChat(personId);
      if (reducedMotion()) close();
      else setClosing(true);
    } catch (failure) {
      const problem = profileLinkProblem(failure);
      setError(problem);
      setStage(/unavailable|own_profile|verification/.test(String((failure as Error)?.message)) ? "error" : "ready");
    }
  }
  return (
    <Modal className="local-profile-sheet group-join-sheet profile-link-sheet" aria-labelledby="profile-link-title" animateOpening={false}
      onClose={close} data-closing={closing || undefined}
      onAnimationEnd={(event) => { if (closing && event.currentTarget === event.target) close(); }}>
      <ProfileLinkPanel name={name} avatar={person ? avatarSrc(person) : ""} stage={stage} error={error}
        initialName={localProfile.name} onStart={(own) => void start(own)} onClose={close} />
    </Modal>
  );
}
