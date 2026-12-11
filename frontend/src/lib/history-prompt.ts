/**
 * "Bring your chat history" after signing in on a new device (docs/specs/chat-history.md "New
 * device"): due after a log-in, device link or recovery on this browser (not after sign-up), until
 * the person chooses a source or closes it. Kept in localStorage so a reload doesn't lose it.
 */
import { observable } from "./store";

const KEY = "socialhub-history-setup";
const read = () => {
  try {
    return localStorage.getItem(KEY) === "due";
  } catch {
    return false;
  }
};
export const historyPrompt = observable({ due: read() });

export function historySetupDue() {
  historyPrompt.due = true;
  try { localStorage.setItem(KEY, "due"); } catch { /* private mode: this page only */ }
}
export function historySetupDone() {
  historyPrompt.due = false;
  try { localStorage.removeItem(KEY); } catch { /* nothing kept */ }
}
/** Core ops that sign an existing account in on this device. */
export const NEW_DEVICE_OPS = new Set(["login", "passkey_login_finish", "pairing_finish", "password_login", "password_login_code", "recover", "authenticator_login"]);
