/** Who sees the connect card (lib/connect-accounts-card.ts). */
import type { BufferView } from "./crosspost";

export const CONNECT_CARD_PREFERENCE = "buffer_connect_card_dismissed";
/** The networks Buffer channels can post to (Discord and Telegram connect directly). */
export const CONNECT_CARD_SERVICES = ["instagram", "facebook", "threads", "twitter", "linkedin", "bluesky", "mastodon"];

export function hasBufferAccount(view: BufferView): boolean {
  if (!view.connected) return false;
  return view.accounts ? view.accounts.some((account) => !account.provider || account.provider === "buffer") : true;
}

/** `dismissed` and `view` are null while unknown: nothing shows, so it never flashes. */
export function showConnectCard({ account, view, dismissed }: { account: boolean; view: BufferView | null; dismissed: boolean | null }): boolean {
  return account && dismissed === false && view !== null && !hasBufferAccount(view);
}
