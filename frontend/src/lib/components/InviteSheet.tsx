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
import { t } from "#lib/i18n";
import type { InviteWords } from "#lib/invite";

type State = { step: "loading" } | { step: "connected" } | { step: "error"; message: string };

/** The sheet's copy. The link names nobody: the invitee sees the name only after connecting. */
export const INVITE_COPY = {
  get invited() { return t("invites.invited"); },
  get signUp() { return t("invites.signUp"); },
  get connected() { return t("invites.connected"); },
};

/** The invite a person sends (lib/invite.ts) in the UI language: pass to `inviteTarget` and `sendInvite`. */
export function inviteWords(): InviteWords {
  return {
    message: (firstName) => firstName ? t("invites.message", { name: firstName }) : t("invites.messageNoName"),
    copied: t("invites.copied"),
    shareTitle: t("invites.shareTitle"),
  };
}

/** What a failed contact invite means for the visitor. */
function inviteError(error: unknown) {
  const code = error instanceof Error ? error.message : "";
  if (/invite_link_unavailable|contact_invite/.test(code)) return t("invites.errorUsed");
  if (/verification_failed|identity_changed/.test(code)) return t("invites.errorMismatch");
  return friendlyError(error, t("invites.openFailed"));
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
      <button type="button" className="close" aria-label={t("invites.a11yClose")} onClick={close} data-component="InviteSheet">×</button>
      <span className="invite-avatar" aria-hidden="true" data-component="InviteSheet">
        {link.fingerprint ? <img src={generatedAvatarSrc(link.fingerprint)} alt="" /> : <PersonIcon />}
      </span>
      {!signedIn ? (
        <>
          <h2 id="invite-sheet-title" data-component="InviteSheet">{INVITE_COPY.invited}</h2>
          <p data-component="InviteSheet">{INVITE_COPY.signUp}</p>
          {openAccount ? (
            <>
              <button type="button" className="button primary" onClick={() => { setAway(true); openAccount("signup"); }} data-component="InviteSheet">{t("invites.signUpButton")}</button>
              <button type="button" className="button outline" onClick={() => { setAway(true); openAccount("login"); }} data-component="InviteSheet">{t("invites.logIn")}</button>
            </>
          ) : (
            <button type="button" className="button outline" onClick={close} data-component="InviteSheet">{t("common.close")}</button>
          )}
        </>
      ) : state.step === "error" ? (
        <>
          <h2 id="invite-sheet-title" data-component="InviteSheet">{t("invites.title")}</h2>
          <p role="alert" data-component="InviteSheet">{state.message}</p>
          <button type="button" className="button outline" onClick={close} data-component="InviteSheet">{t("common.close")}</button>
        </>
      ) : state.step === "loading" ? (
        <>
          <h2 id="invite-sheet-title" data-component="InviteSheet">{INVITE_COPY.invited}</h2>
          <p role="status" data-component="InviteSheet">{t("invites.checking")}</p>
        </>
      ) : (
        <>
          <h2 id="invite-sheet-title" data-component="InviteSheet">{t("invites.connectedTitle")}</h2>
          <p data-component="InviteSheet">{INVITE_COPY.connected}</p>
          <button type="button" className="button primary" onClick={close} data-component="InviteSheet">{t("common.done")}</button>
        </>
      )}
    </Modal>
  );
}
