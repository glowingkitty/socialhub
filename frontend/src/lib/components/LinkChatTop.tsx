/**
 * The top of a 1:1 chat that started through a profile link (docs/specs/profile-links.md).
 *
 * - `side: "owner"`, the link owner's side: "<name> wrote via your profile link", with one action,
 *   "We've met in person". It asks to confirm, then sends the normal met request; they are
 *   connected (and see each other's private profiles) only when the other person accepts.
 *   Nothing is automatic, and a link chat never shares the private profile (owner, 6 Dec 2026).
 * - `side: "guest"`, the guest's side (no account), at the very top of the history: what
 *   SocialHub is and why to sign up; the chat comes along when they do.
 *
 * Apple: `LinkChatTop.swift`.
 */
import { useState } from "react";
import Modal from "#lib/Modal";
import { friendlyError } from "#lib/backend/errors";
import { t, tRich, useLanguage } from "#lib/i18n";
import "./LinkChatTop.css";

interface OwnerProps {
  /** Their name (the one they introduced themselves with). */
  name: string;
  /** You already asked; waiting for them to confirm. */
  asked: boolean;
  /** Send the met request. */
  onMet: () => Promise<void>;
}

function OwnerTop({ name, asked, onMet, accept }: OwnerProps & { accept: boolean }) {
  useLanguage();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [metOpen, setMetOpen] = useState(false);
  const first = name.split(" ")[0] || name;
  async function send() {
    if (busy) return;
    setBusy(true);
    setError("");
    try {
      await onMet();
      setMetOpen(false);
    } catch (failure) {
      setError(friendlyError(failure, t("chats.requestsSendError")));
    } finally {
      setBusy(false);
    }
  }
  return (
    <div className="lct" data-component="LinkChatTop">
      <p className="lct-text" data-component="LinkChatTop">
        {accept ? t("chats.metIncoming", { name }) : tRich("chats.linkWrote", { name, b: (chunks) => <strong>{chunks}</strong> })}
      </p>
      <div className="lct-actions" data-component="LinkChatTop">
        <button type="button" className="button outline" disabled={asked} onClick={() => setMetOpen(true)} data-component="LinkChatTop">
          {asked ? t("chats.waitingConfirm", { name: first }) : t("chats.weveMet")}
        </button>
      </div>
      {error && !metOpen ? <p className="lct-error" role="alert" data-component="LinkChatTop">{error}</p> : null}
      {metOpen ? (
        <Modal className="modal lct-met" aria-labelledby="lct-met-title" onClose={() => setMetOpen(false)} data-component="LinkChatTop">
          <h2 id="lct-met-title">{t("chats.metTitle", { name: first })}</h2>
          <p>{t("chats.metBody", { name: first })}</p>
          {error ? <p className="lct-error" role="alert">{error}</p> : null}
          <button type="button" className="button primary" disabled={busy} onClick={() => void send()}>
            {busy ? t("chats.sending") : t("chats.yesMet")}
          </button>
          <button type="button" className="button outline" onClick={() => setMetOpen(false)}>{t("chats.notNow")}</button>
        </Modal>
      ) : null}
    </div>
  );
}

interface GuestProps {
  onSignup: () => void;
}

function GuestCard({ onSignup }: GuestProps) {
  useLanguage();
  return (
    <aside className="lct lct-guest" aria-labelledby="lct-guest-title" data-component="LinkChatTop">
      <h2 id="lct-guest-title" className="lct-title" data-component="LinkChatTop">{t("chats.guestTitle")}</h2>
      <p className="lct-text" data-component="LinkChatTop">{t("chats.guestBody1")}</p>
      <p className="lct-text" data-component="LinkChatTop">{t("chats.guestBody2")}</p>
      <div className="lct-actions" data-component="LinkChatTop">
        <button type="button" className="button primary" onClick={onSignup} data-component="LinkChatTop">{t("chats.signUp")}</button>
      </div>
    </aside>
  );
}

export type LinkChatTopProps = ({ side: "owner" } & OwnerProps) | ({ side: "guest" } & GuestProps)
  | ({ side: "accept" } & Omit<OwnerProps, "asked">);

export default function LinkChatTop(props: LinkChatTopProps) {
  if (props.side === "guest") return <GuestCard {...props} />;
  return <OwnerTop {...props} asked={props.side === "owner" && props.asked} accept={props.side === "accept"} />;
}
