import { useEffect, useRef, useState } from "react";
import Modal from "#lib/Modal";
import { friendlyError } from "#lib/backend/errors";
import { t } from "#lib/i18n";
import { browserInviteEnvironment, contactInviteTargets, DEMO_INVITE_LINK, sendInvite, type InviteTarget } from "#lib/invite";
import type { SavedContact } from "#lib/types";
import { inviteWords } from "./InviteSheet";
import PlatformIcon from "./PlatformIcon";
import Icon from "./Icon";
import "./InviteSheet.css";

interface Props {
  contact: Pick<SavedContact, "id" | "phone" | "accounts">;
  prepare?: (id: string) => Promise<string>;
  revoke?: (link: string) => Promise<void>;
  notify: (message: string) => void;
  onClose: () => void;
}

export default function ContactInviteChooser({ contact, prepare, revoke, notify, onClose }: Props) {
  const [link, setLink] = useState(prepare ? "" : DEMO_INVITE_LINK);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const preparing = useRef<Promise<string> | null>(null);
  const words = inviteWords();

  useEffect(() => {
    if (!prepare) return;
    let active = true;
    // Preparing before the channel tap keeps clipboard and share under browser user activation.
    preparing.current ??= prepare(contact.id);
    void preparing.current.then(
      (url) => { if (active) setLink(url); },
      (cause: unknown) => { if (active) setError(friendlyError(cause, t("invites.linkFailed"))); },
    );
    return () => { active = false; };
  }, [contact.id, prepare]);

  const close = () => { if (!busy) onClose(); };
  async function send(target: InviteTarget) {
    setBusy(true);
    setError("");
    try {
      const environment = browserInviteEnvironment(notify);
      environment.words = words;
      const open = environment.open;
      environment.open = (href) => {
        if (navigator.userActivation?.isActive === false) location.assign(href);
        else open(href);
      };
      if (await sendInvite(target, environment) !== "dismissed") onClose();
    } catch (cause) {
      setError(friendlyError(cause, t("profile.inviteFailed")));
    } finally {
      setBusy(false);
    }
  }

  async function revokeLink() {
    if (!revoke) return;
    setBusy(true);
    setError("");
    try {
      await revoke(link);
      notify(t("invites.revoked"));
      onClose();
    } catch (cause) {
      setError(cause instanceof Error && cause.message.includes("invite_already_claimed")
        ? t("invites.alreadyClaimed")
        : friendlyError(cause, t("invites.revokeFailed")));
    } finally {
      setBusy(false);
    }
  }

  return (
    <Modal className="modal invite-sheet" data-component="InviteSheet" aria-labelledby="contact-invite-title" onClose={close}>
      <button type="button" className="close" data-component="InviteSheet" aria-label={t("invites.a11yClose")} disabled={busy} onClick={close}>×</button>
      <h2 id="contact-invite-title" data-component="InviteSheet">{t("invites.chooseChannel")}</h2>
      {!link && !error ? <p role="status">{t("invites.preparing")}</p> : null}
      {error ? <p role="alert">{error}</p> : null}
      {link && contactInviteTargets(contact, link, words).map((target) => (
        <button className="button outline invite-channel" type="button" key={target.kind} disabled={busy} onClick={() => void send(target)}>
          {target.kind === "share" ? <Icon name="share" width={22} height={22} /> : <PlatformIcon size={22} platform={target.kind === "sms" ? "phone" : target.kind} />}
          {t(`invites.${target.kind}`)}
        </button>
      ))}
      {link && revoke ? <button className="button outline" type="button" disabled={busy} onClick={() => void revokeLink()}>{t("invites.revoke")}</button> : null}
    </Modal>
  );
}
