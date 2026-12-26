import { REAL_BACKEND } from "#lib/backend/mode";
import { demo } from "#lib/demo";
import { isDemoFiller } from "#lib/demo-filler";
import { localProfile } from "#lib/local-profile";

/** Without an account, but with contacts, chats or a connection in this browser. The live build keeps
 * the fixture people in `demo.people`; only its live (`acct:`) people are real (Apple: `livePeople`). */
export function hasGuestData() {
  return !!(demo.contacts.length || demo.conversations.length ||
    demo.people.some((person) => person.connected && !isDemoFiller(person) && (!REAL_BACKEND || person.id.startsWith("acct:"))));
}

/** Someone new here: no data in this browser and no name chosen for a guest profile. */
export const isVisitor = () => !hasGuestData() && !localProfile.name.trim() && !localProfile.consent;
