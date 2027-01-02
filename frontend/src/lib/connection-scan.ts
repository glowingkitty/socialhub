import { parseConnectionQr, type ConnectionCode } from "./connection-qr";
import { heldLink, heldPeer } from "./connect-claim";
import { waitsFor } from "./scan-chats";
import { observable } from "./store";

/** `link`: the code came with the address (a phone's own camera), not from the scanner in the app. */
export const connectionScan = observable({ code: null as ConnectionCode | null, link: false });

export function queueConnectionScan(code: ConnectionCode) {
  connectionScan.link = false;
  connectionScan.code = code;
}

export function captureConnectionScan() {
  // Reloaded while connecting: the code is no longer in the address, this tab still holds it.
  const link = location.pathname === "/connect" ? location.hash : heldLink();
  // Their profile is open or was: a reload stays where it is, and the first message finds the ticket again.
  if (location.pathname !== "/connect" && waitsFor(heldPeer())) return;
  if (!link) return;
  const code = parseConnectionQr(`${location.origin}/connect${link}`);
  history.replaceState(history.state, "", "/#people");
  if (!code) return;
  queueConnectionScan(code);
  connectionScan.link = true;
}
