import { parseConnectionQr, type ConnectionCode } from "./connection-qr";
import { observable } from "./store";

/** `link`: the code came with the address (a phone's own camera), not from the scanner in the app. */
export const connectionScan = observable({ code: null as ConnectionCode | null, link: false });

export function queueConnectionScan(code: ConnectionCode) {
  connectionScan.link = false;
  connectionScan.code = code;
}

export function captureConnectionScan() {
  if (location.pathname !== "/connect") return;
  const code = parseConnectionQr(location.href);
  history.replaceState(history.state, "", "/#people");
  if (!code) return;
  queueConnectionScan(code);
  connectionScan.link = true;
}
