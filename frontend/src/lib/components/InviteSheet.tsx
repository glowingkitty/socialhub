import { useEffect, useState } from "react";
import { useStore } from "#lib/store";
import { backend, REAL_BACKEND } from "#lib/backend";
import { friendlyError } from "#lib/backend/errors";
import { useGuestAccount } from "#lib/backend/guest";
import { clearInvite, invite } from "#lib/invite-link";
import InvitePrompt, { type InvitePromptState } from "./InvitePrompt";
import { t } from "#lib/i18n";
import type { InviteWords } from "#lib/invite";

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
  const [state, setState] = useState<InvitePromptState>({ step: "loading" });
  const [away, setAway] = useState(false);
  const [connecting, setConnecting] = useState(false);

  useEffect(() => {
    if (!link?.forContact || !signedIn) return;
    if (!invites?.inspectContact) {
      setState({ step: "error", message: t("invites.liveOnly") });
      return;
    }
    let active = true;
    setState({ step: "loading" });
    void invites.inspectContact(link).then(
      ({ name }) => { if (active) setState({ step: "consent", name }); },
      (error) => { if (active) setState({ step: "error", message: inviteError(error) }); },
    );
    return () => { active = false; };
  }, [link, signedIn, invites]);

  if (!link?.forContact || (away && !signedIn)) return null;
  const close = () => {
    if (!connecting) clearInvite();
  };
  async function connect() {
    if (!link || !invites?.redeemContact || connecting) return;
    setConnecting(true);
    try {
      await invites.redeemContact(link);
      setState({ step: "connected" });
    } catch (error) {
      setState({ step: "error", message: inviteError(error) });
    } finally {
      setConnecting(false);
    }
  }
  return <InvitePrompt fingerprint={link.fingerprint} signedIn={signedIn} state={state} connecting={connecting}
    close={close} connect={() => void connect()} openAccount={openAccount ? (tab) => { setAway(true); openAccount(tab); } : undefined} />;
}
