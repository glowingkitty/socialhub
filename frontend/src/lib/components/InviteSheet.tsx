import { useEffect, useState } from "react";
import Modal from "#lib/Modal";
import { useStore } from "#lib/store";
import { backend, REAL_BACKEND } from "#lib/backend";
import { friendlyError } from "#lib/backend/errors";
import { useGuestAccount } from "#lib/backend/guest";
import { clearInvite, invite } from "#lib/invite-link";
import { generatedAvatarSrc } from "#lib/generated-avatar";
import PersonIcon from "./PersonIcon";
import "./InviteSheet.css";

type State =
  | { step: "loading" }
  | { step: "ask"; avatar: string }
  | { step: "sending"; avatar: string }
  | { step: "sent"; avatar: string }
  | { step: "connected"; avatar: string }
  | { step: "error"; message: string };

/** What a failed link check or request means for the visitor. */
function inviteError(error: unknown, name: string) {
  const code = error instanceof Error ? error.message : "";
  if (/invite_link_unavailable/.test(code)) return `This invite link has expired or was reset. Ask ${name} for a new one, or scan their code when you meet.`;
  if (/own_invite_link/.test(code)) return "This is your own invite link. Send it to people you’ve met.";
  if (/verification_failed|identity_changed/.test(code)) return "This link doesn’t match the person it names. Ask them to send it again.";
  if (/rate_limited/.test(code)) return "Too many requests right now. Try again later.";
  return friendlyError(error, "Couldn’t open this invite link. Try again.");
}

/**
 * Opened from someone's invite link (docs/specs/invite-links.md). Signed out or as a guest: sign
 * up first (no request without an account; in person, scanning their code still works). Signed
 * in: send them a request, carrying your private name and photo end-to-end encrypted; they decide
 * whether you've met.
 */
export default function InviteSheet() {
  useStore();
  const link = invite.link;
  const openAccount = useGuestAccount();
  const invites = backend().invites;
  const signedIn = !!invites?.available() && (!REAL_BACKEND || !openAccount);
  const [state, setState] = useState<State>({ step: "loading" });
  // Out of the way while the sign-up or log-in sheet is open; back once signed in.
  const [away, setAway] = useState(false);
  const name = link?.name || "them";
  const title = link?.name || "Someone";

  useEffect(() => {
    if (!link || !signedIn || !invites) return;
    let active = true;
    setState({ step: "loading" });
    if (link.forContact && invites.redeemContact) {
      void invites.redeemContact(link).then(
        () => { if (active) setState({ step: "connected", avatar: "" }); },
        (error) => { if (active) setState({ step: "error", message: inviteError(error, name) }); },
      );
      return () => { active = false; };
    }
    invites.inspect(link).then(
      (found) => {
        if (!active) return;
        setState({ step: found.connected ? "connected" : found.pending ? "sent" : "ask", avatar: found.avatar });
      },
      (error) => active && setState({ step: "error", message: inviteError(error, name) }),
    );
    return () => { active = false; };
  }, [link?.token, signedIn]);

  if (!link || (away && !signedIn)) return null;
  const close = () => clearInvite();
  async function send() {
    if (!link || !invites || state.step !== "ask") return;
    setState({ step: "sending", avatar: state.avatar });
    try {
      await invites.send(link);
      setState({ step: "sent", avatar: state.avatar });
    } catch (error) {
      setState({ step: "error", message: inviteError(error, name) });
    }
  }
  const avatar = "avatar" in state ? state.avatar : "";
  return (
    <Modal className="modal invite-sheet" aria-labelledby="invite-sheet-title" onClose={close} data-component="InviteSheet">
      <button type="button" className="close" aria-label="Close invite" onClick={close} data-component="InviteSheet">×</button>
      <span className="invite-avatar" aria-hidden="true" data-component="InviteSheet">
        {avatar ? <img src={avatar} alt="" /> : link.fingerprint ? <img src={generatedAvatarSrc(link.fingerprint)} alt="" /> : <PersonIcon />}
      </span>
      {!signedIn ? (
        <>
          <h2 id="invite-sheet-title" data-component="InviteSheet">{title} invited you to connect</h2>
          <p data-component="InviteSheet">
            {link.forContact ? `Create an account to connect with ${name}.` : <>Sign up to send {name} a connection request. {name === "them" ? "They decide" : `${name} decides`} whether you’ve met.</>}
          </p>
          <p className="muted" data-component="InviteSheet">Without an account you can still connect in person: scan their code when you meet.</p>
          {openAccount ? (
            <>
              <button type="button" className="button primary" onClick={() => { setAway(true); openAccount("signup"); }} data-component="InviteSheet">Sign up</button>
              <button type="button" className="button outline" onClick={() => { setAway(true); openAccount("login"); }} data-component="InviteSheet">Log in</button>
            </>
          ) : (
            <button type="button" className="button outline" onClick={close} data-component="InviteSheet">Close</button>
          )}
        </>
      ) : state.step === "error" ? (
        <>
          <h2 id="invite-sheet-title" data-component="InviteSheet">Invite link</h2>
          <p role="alert" data-component="InviteSheet">{state.message}</p>
          <button type="button" className="button outline" onClick={close} data-component="InviteSheet">Close</button>
        </>
      ) : state.step === "loading" ? (
        <>
          <h2 id="invite-sheet-title" data-component="InviteSheet">{title} invited you to connect</h2>
          <p role="status" data-component="InviteSheet">Checking the link…</p>
        </>
      ) : state.step === "connected" ? (
        <>
          <h2 id="invite-sheet-title" data-component="InviteSheet">{link.forContact ? "You’re connected" : "You’re already connected"}</h2>
          <p data-component="InviteSheet">You and {name} are connected.</p>
          <button type="button" className="button primary" onClick={close} data-component="InviteSheet">Done</button>
        </>
      ) : state.step === "sent" ? (
        <>
          <h2 id="invite-sheet-title" data-component="InviteSheet">Request sent</h2>
          <p role="status" data-component="InviteSheet">{name === "them" ? "They’ll" : `${name} will`} see it in People. You’re connected once {name === "them" ? "they" : name} confirms you’ve met.</p>
          <button type="button" className="button primary" onClick={close} data-component="InviteSheet">Done</button>
        </>
      ) : (
        <>
          <h2 id="invite-sheet-title" data-component="InviteSheet">{title} invited you to connect</h2>
          <p data-component="InviteSheet">Send {name} a connection request? They’ll see your private name and photo, end-to-end encrypted, and decide whether you’ve met.</p>
          <button type="button" className="button primary" disabled={state.step === "sending"} onClick={() => void send()} data-component="InviteSheet">
            {state.step === "sending" ? "Sending…" : "Send connection request"}
          </button>
          <button type="button" className="button outline" onClick={close} data-component="InviteSheet">Not now</button>
        </>
      )}
    </Modal>
  );
}
