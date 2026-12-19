/** Invite for a saved contact who is not on SocialHub (the profile's Invite button and the empty tabs). */
import { backend, REAL_BACKEND } from "./backend";
import { notify } from "./demo";
import { t } from "./i18n";
import { copyContactInvite, DEMO_INVITE_LINK, inviteHref, messageTarget, openContactChat } from "./invite";
import { linkedProfileId } from "./private-messengers";
import type { SavedContact } from "./types";

export function canInviteContact(contact: SavedContact): boolean {
  const imported = contact.imported ?? (!!contact.importSource || !!contact.notMet);
  return imported && !linkedProfileId(contact)
    && !contact.accounts?.some((account) => account.kind === "socialhub-peer")
    && (!REAL_BACKEND || !!backend().invites?.available());
}

let busy = false;
/**
 * Opens the first way to reach them with the invite text (and the one-time link) filled in where
 * the messenger's link supports it (WhatsApp, SMS, email); otherwise copies it, says so, and opens
 * the chat. Call it straight from the tap: the copy starts there.
 */
export function inviteContact(contact: SavedContact) {
  const target = messageTarget(contact);
  if (!target) { notify(t("profile.noMessenger")); return; }
  if (busy) return;
  busy = true;
  const text = (backend().invites?.contactLink?.(contact.id) ?? Promise.resolve(DEMO_INVITE_LINK))
    .then((link) => `${t("invites.messageNoName")} ${link}`);
  const prefilled = target.kind === "whatsapp" || target.kind === "sms" || target.kind === "email";
  if (prefilled) {
    void text.then((message) => openContactChat(inviteHref(target, message).href), () => notify(t("invites.linkFailed")))
      .finally(() => { busy = false; });
    return;
  }
  void Promise.allSettled([copyContactInvite(text), text]).then(([copied, message]) => {
    notify(message.status === "rejected" ? t("invites.linkFailed") : copied.status === "fulfilled" ? t("invites.copied") : t("invites.copyFailed"));
    openContactChat(target.href);
  }).finally(() => { busy = false; });
}
