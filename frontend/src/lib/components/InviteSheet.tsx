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

type State = { step: "loading" } | { step: "connected" } | { step: "error"; message: string };

/** The sheet's copy. The link names nobody: the invitee sees the name only after connecting. */
export const INVITE_COPY = {
  invited: "You’re invited to SocialHub",
  signUp: "Create an account to connect with the person who sent you this invite.",
  connected: "Their name and photo are in People now.",
} as const;

/** What a failed contact invite means for the visitor. */
function inviteError(error: unknown) {
  const code = error instanceof Error ? error.message : "";
  if (/invite_link_unavailable|contact_invite/.test(code)) return "This invite has been used or has expired. Ask for a new one, or scan their code when you meet.";
  if (/verification_failed|identity_changed/.test(code)) return "This invite doesn’t match the person it names. Ask them to send it again.";
  return friendlyError(error, "Couldn’t open this invite. Try again.");
}

/**
 * A contact invite (docs/specs/invite-links.md): someone saved you as a contact and sent you a
 * single-use link to join SocialHub and connect with them. Connecting needs an account, so a
 * signed-out visitor is offered sign-up here. (Profile links never show this: they open the
 * person's profile straight away, lib/profile-link.ts.)
 */
export default function InviteSheet() {
  useStore();
  const link = invite.link;
  const openAccount = useGuestAccount();
  const invites = backend().invites;
  const signedIn = !!invites?.available() && (!REAL_BACKEND || !openAccount);
  const [state, setState] = useState<State>({ step: "loading" });
  const [away, setAway] = useState(false);

  useEffect(() => {
    if (!link?.forContact || !signedIn || !invites?.redeemContact) return;
    let active = true;
    setState({ step: "loading" });
    void invites.redeemContact(link).then(
      () => { if (active) setState({ step: "connected" }); },
      (error) => { if (active) setState({ step: "error", message: inviteError(error) }); },
    );
    return () => { active = false; };
  }, [link?.token, signedIn]);

  if (!link?.forContact || (away && !signedIn)) return null;
  const close = () => clearInvite();
  return (
    <Modal className="modal invite-sheet" aria-labelledby="invite-sheet-title" onClose={close} data-component="InviteSheet">
      <button type="button" className="close" aria-label="Close invite" onClick={close} data-component="InviteSheet">×</button>
      <span className="invite-avatar" aria-hidden="true" data-component="InviteSheet">
        {link.fingerprint ? <img src={generatedAvatarSrc(link.fingerprint)} alt="" /> : <PersonIcon />}
      </span>
      {!signedIn ? (
        <>
          <h2 id="invite-sheet-title" data-component="InviteSheet">{INVITE_COPY.invited}</h2>
          <p data-component="InviteSheet">{INVITE_COPY.signUp}</p>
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
          <h2 id="invite-sheet-title" data-component="InviteSheet">Invite</h2>
          <p role="alert" data-component="InviteSheet">{state.message}</p>
          <button type="button" className="button outline" onClick={close} data-component="InviteSheet">Close</button>
        </>
      ) : state.step === "loading" ? (
        <>
          <h2 id="invite-sheet-title" data-component="InviteSheet">{INVITE_COPY.invited}</h2>
          <p role="status" data-component="InviteSheet">Checking the invite…</p>
        </>
      ) : (
        <>
          <h2 id="invite-sheet-title" data-component="InviteSheet">You’re connected</h2>
          <p data-component="InviteSheet">{INVITE_COPY.connected}</p>
          <button type="button" className="button primary" onClick={close} data-component="InviteSheet">Done</button>
        </>
      )}
    </Modal>
  );
}
