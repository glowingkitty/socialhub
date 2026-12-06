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
import "./LinkChatTop.css";

interface OwnerProps {
  /** Their name (the one they introduced themselves with). */
  name: string;
  /** You already asked; waiting for them to confirm. */
  asked: boolean;
  /** Send the met request. */
  onMet: () => Promise<void>;
}

function OwnerTop({ name, asked, onMet }: OwnerProps) {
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
      setError(friendlyError(failure, "Couldn’t send it. Try again."));
    } finally {
      setBusy(false);
    }
  }
  return (
    <div className="lct" data-component="LinkChatTop">
      <p className="lct-text" data-component="LinkChatTop">
        <strong>{name}</strong> wrote via your profile link. You haven’t met in person.
      </p>
      <div className="lct-actions" data-component="LinkChatTop">
        <button type="button" className="button outline" disabled={asked} onClick={() => setMetOpen(true)} data-component="LinkChatTop">
          {asked ? `Waiting for ${first} to confirm` : "We’ve met in person"}
        </button>
      </div>
      {error && !metOpen ? <p className="lct-error" role="alert" data-component="LinkChatTop">{error}</p> : null}
      {metOpen ? (
        <Modal className="modal lct-met" aria-labelledby="lct-met-title" onClose={() => setMetOpen(false)} data-component="LinkChatTop">
          <h2 id="lct-met-title">Met {first} in person?</h2>
          <p>
            Only if you really have. {first} gets a request to confirm. Once they do, you’re connected and
            see each other’s private profiles.
          </p>
          {error ? <p className="lct-error" role="alert">{error}</p> : null}
          <button type="button" className="button primary" disabled={busy} onClick={() => void send()}>
            {busy ? "Sending…" : "Yes, we’ve met"}
          </button>
          <button type="button" className="button outline" onClick={() => setMetOpen(false)}>Not now</button>
        </Modal>
      ) : null}
    </div>
  );
}

interface GuestProps {
  onSignup: () => void;
}

function GuestCard({ onSignup }: GuestProps) {
  return (
    <aside className="lct lct-guest" aria-labelledby="lct-guest-title" data-component="LinkChatTop">
      <h2 id="lct-guest-title" className="lct-title" data-component="LinkChatTop">This is SocialHub</h2>
      <p className="lct-text" data-component="LinkChatTop">
        A private social network for the people you’ve met in person. Your chats are end-to-end encrypted.
      </p>
      <p className="lct-text" data-component="LinkChatTop">
        Sign up to keep your chats on all your devices, post, and use everything else. This chat comes with you.
      </p>
      <div className="lct-actions" data-component="LinkChatTop">
        <button type="button" className="button primary" onClick={onSignup} data-component="LinkChatTop">Sign up</button>
      </div>
    </aside>
  );
}

export type LinkChatTopProps = ({ side: "owner" } & OwnerProps) | ({ side: "guest" } & GuestProps);

export default function LinkChatTop(props: LinkChatTopProps) {
  return props.side === "owner" ? <OwnerTop {...props} /> : <GuestCard {...props} />;
}
