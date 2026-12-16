/**
 * The dismissible "Post once, share everywhere" card at the top of Posts (docs/specs/crossposting.md
 * "Connect card"). Shown to a signed-in account that has no Buffer connected and hasn't closed it.
 * Closing it or connecting Buffer hides it for good, kept in the account's encrypted preferences
 * (all its devices) with a copy here. Native: ConnectAccountsCard.swift in SocialHubKit.
 */
import { backend } from "./backend";
import type { BufferView } from "./crosspost";
import { observable } from "./store";
import { CONNECT_CARD_PREFERENCE, hasBufferAccount } from "./connect-accounts-card-rules";

export * from "./connect-accounts-card-rules";

/** The loaded account's choice; and Settings → Connected accounts requests (AppShell opens it). */
export const connectCard = observable<{ account: string | null; dismissed: boolean | null; settingsRequest: number }>({
  account: null, dismissed: null, settingsRequest: 0,
});

const key = (account: string) => `socialhub.buffer-connect-card.${account}`;
const cached = (account: string) => {
  try { return localStorage.getItem(key(account)) === "1"; } catch { return false; }
};
function remember(account: string) {
  try { localStorage.setItem(key(account), "1"); } catch { /* Optional local copy. */ }
}

export async function loadConnectCard(account: string) {
  if (connectCard.account !== account) {
    connectCard.account = account;
    connectCard.dismissed = cached(account) ? true : null;
  }
  const settings = await backend().preferences?.get().catch(() => null);
  if (!settings || connectCard.account !== account) return;
  if (settings[CONNECT_CARD_PREFERENCE] === true) {
    connectCard.dismissed = true;
    remember(account);
  } else if (connectCard.dismissed || cached(account)) {
    // Closed here but never saved for the account (offline): save it now.
    await dismissConnectCard(account);
  } else {
    connectCard.dismissed = false;
  }
}

/** Close, or Buffer got connected: hidden for good on every device of the account. */
export async function dismissConnectCard(account = connectCard.account) {
  if (!account) return;
  connectCard.account = account;
  connectCard.dismissed = true;
  remember(account);
  await backend().preferences?.set(CONNECT_CARD_PREFERENCE, true).catch(() => {});
}

/** Every time the connection is read or changed. */
export function noteBufferConnection(view: BufferView, account: string | null | undefined) {
  if (!account || !hasBufferAccount(view) || (connectCard.account === account && connectCard.dismissed)) return;
  void dismissConnectCard(account);
}
