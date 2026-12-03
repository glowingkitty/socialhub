import { parseConnectionQr, type ConnectionCode } from "./connection-qr";
import { observable } from "./store";

export const connectionScan = observable({ code: null as ConnectionCode | null });

export function queueConnectionScan(code: ConnectionCode) {
  connectionScan.code = code;
}

export function captureConnectionScan() {
  if (location.pathname !== "/connect") return;
  const code = parseConnectionQr(location.href);
  history.replaceState(history.state, "", "/#chats");
  if (code) queueConnectionScan(code);
}
