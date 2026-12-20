/**
 * Share a public profile (owner, 5 Dec 2026; lib/profile-share.ts): the shared bottom sheet
 * (ShareSheet) with the short link to the PUBLIC profile, its QR code, Copy, the system share
 * sheet where the browser has one and the recent chats. Never a key, private data or the
 * in-person "we've met" QR token. Apple: `ProfileShareSheet`.
 */
import { demo } from "#lib/demo";
import { useGuestAccount } from "#lib/backend/guest";
import { t, useLanguage } from "#lib/i18n";
import { profileShareUrl } from "#lib/profile-share";
import { profileLinkId } from "#lib/short-link";
import { shareRecipients } from "#lib/share-recipients";
import type { Person } from "#lib/types";
import ShareSheet, { useShortLink } from "./ShareSheet";

export default function ProfileShareSheet({ person, onClose }: { person: Person; onClose: () => void }) {
  useLanguage();
  const guest = useGuestAccount();
  const short = useShortLink("profile", profileLinkId(person.id));
  const first = person.name.trim().split(/\s+/)[0] || person.name;
  const chats = guest ? [] : shareRecipients(demo.conversations, demo.people, "public", undefined, false)
    .filter((chat) => !(chat.personIds.length === 1 && chat.personIds[0] === person.id));
  return <ShareSheet heading={t("profile.shareProfileOf", { name: first })} onClose={onClose} linkLabel={t("profile.profileLinkLabel")}
    url={short.url} pending={!short.url && !short.failed} failed={short.failed} onRetry={short.retry}
    recipientLink={profileShareUrl(person)} chats={chats}
    note={t("profile.shareNote", { name: first })} />;
}
