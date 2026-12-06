/**
 * The top of a 1:1 chat that started through a profile link (docs/specs/profile-links.md).
 *
 * - `side: "owner"`, the link owner's side: "<name> wrote via your profile link", with "Share my
 *   private profile" and "We've met in person". Neither happens by itself. Someone who came
 *   through a link is not met: "met" needs the in-person QR scan (it proves you were together),
 *   so the second action explains that and offers the QR flow instead of marking anyone.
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
  /** Your private profile was already shared with them from this device. */
  shared: boolean;
  onShare: () => Promise<void>;
  /** Open your in-person code (Share) or the scanner. */
  onShowCode: () => void;
  onScan: () => void;
}

function OwnerTop({ name, shared, onShare, onShowCode, onScan }: OwnerProps) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [metOpen, setMetOpen] = useState(false);
  async function share() {
    if (busy || shared) return;
    setBusy(true);
    setError("");
    try {
      await onShare();
    } catch (failure) {
      setError(friendlyError(failure, "Couldn’t share your private profile. Try again."));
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
        <button type="button" className="button outline" disabled={busy || shared} onClick={() => void share()} data-component="LinkChatTop">
          {shared ? "Private profile shared" : busy ? "Sharing…" : "Share my private profile"}
        </button>
        <button type="button" className="button outline" onClick={() => setMetOpen(true)} data-component="LinkChatTop">We’ve met in person</button>
      </div>
      {error ? <p className="lct-error" role="alert" data-component="LinkChatTop">{error}</p> : null}
      {metOpen ? (
        <Modal className="modal lct-met" aria-labelledby="lct-met-title" onClose={() => setMetOpen(false)} data-component="LinkChatTop">
          <h2 id="lct-met-title">Met {name} in person?</h2>
          <p>
            On SocialHub, “met” means you were together: you scan each other’s code in person. A profile
            link can’t do that, so {name} isn’t marked as met.
          </p>
          <p className="muted">Next time you meet, show your code or scan theirs.</p>
          <button type="button" className="button primary" onClick={() => { setMetOpen(false); onShowCode(); }}>Show my code</button>
          <button type="button" className="button outline" onClick={() => { setMetOpen(false); onScan(); }}>Scan their code</button>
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
