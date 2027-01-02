/**
 * The first thing `/connect` runs (vite.config.ts puts it ahead of everything else, so it imports
 * nothing): it trades the scanned code, which counts for about a minute, for the server's ticket,
 * which counts for ten. From then on a slow connection only means waiting (owner, 27 Dec 2026).
 *
 * The server sees what it always saw: the code alone, from nobody in particular. The profile key in
 * the link stays here. Code, key and ticket are kept in this tab only (sessionStorage), so a reload
 * goes on where it was, and go when the connection is made, closed or refused, or the ticket ends.
 */
const API = import.meta.env?.VITE_SOCIALHUB_API_URL || "http://localhost:8017";
const STORAGE = "socialhub-connection-claim";
/** The server keeps a ticket for 600 s; counted here from before it was asked for. */
const TICKET_MS = 590_000;
/** A new person's code shows while their device still registers its key: then it is unknown for a moment. */
const UNKNOWN_WAITS_MS = [1_500, 3_000];

export interface Claimed { ticket: string; peer: Record<string, unknown>; profile: unknown }
interface Held { hash: string; token: string; until: number; answer?: Claimed }

let held: Held | null = read();
let asking: { token: string; answer: Promise<Claimed> } | undefined;

function read(): Held | null {
  try {
    const value = JSON.parse(sessionStorage.getItem(STORAGE) ?? "null") as Held | null;
    if (value && value.until > Date.now() && typeof value.token === "string") return value;
    sessionStorage.removeItem(STORAGE);
  } catch { /* No storage: it lives as long as the page. */ }
  return null;
}
function hold(next: Held) {
  held = next;
  try { sessionStorage.setItem(STORAGE, JSON.stringify(next)); } catch { /* See `read`. */ }
}
const current = () => (held && held.until > Date.now() ? held : null);

/** The `#…` part of the link this tab is still connecting with, if any. */
export const heldLink = () => current()?.hash || null;
/** The account this tab holds a ticket for, once the server has answered. */
export const heldPeer = () => (current()?.answer?.peer.id as string | undefined) ?? null;
export const holdsClaim = (token: string) => current()?.token === token;
export function releaseClaim() {
  held = null;
  asking = undefined;
  try { sessionStorage.removeItem(STORAGE); } catch { /* See `read`. */ }
}

/** The server's answer for this code; asked for again by itself until there is one. */
export function claimCode(token: string, hash = ""): Promise<Claimed> {
  if (asking?.token === token) return asking.answer;
  const known = current();
  if (known?.token === token && known.answer) return Promise.resolve(known.answer);
  if (known?.token !== token) hold({ hash, token, until: Date.now() + TICKET_MS });
  const answer = ask(token);
  asking = { token, answer };
  answer.catch(() => { if (asking?.answer === answer) asking = undefined; });
  return answer;
}

function ask(token: string): Promise<Claimed> {
  const giveUp = Date.now() + TICKET_MS;
  return new Promise((resolve, reject) => {
    let open = 0, tries = 0, unknown = 0, done = false;
    let refused: Error | undefined;
    const settle = () => {
      if (done || !refused || open) return;
      done = true;
      reject(refused);
    };
    const attempt = async () => {
      if (done || refused || !holdsClaim(token)) return;
      if (Date.now() > giveUp) { refused = new Error("transport_failed"); return settle(); }
      const asked = Date.now();
      const nth = tries++;
      open++;
      // Lost on the way or only slow, nobody can tell: ask once more beside it, never cut it off.
      const beside = setTimeout(() => void attempt(), 8_000 * 2 ** Math.min(nth, 3));
      let wait = Math.min(8_000, 500 * 2 ** nth);
      try {
        const response = await fetch(`${API}/connections/code/preview`, {
          method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify({ token }),
          credentials: "omit", referrerPolicy: "no-referrer",
        });
        const body = await response.json();
        if (response.ok) {
          if (!done && holdsClaim(token)) {
            done = true;
            hold({ ...held!, until: asked + TICKET_MS, answer: body });
            resolve(body);
          }
          return;
        }
        if (response.status === 404 && unknown < UNKNOWN_WAITS_MS.length) wait = UNKNOWN_WAITS_MS[unknown++];
        else if (response.status === 429) wait = 5_000;
        else if (response.status < 500)
          // A code that grew too old while it was unknown must not blame someone's clock.
          refused ??= new Error(unknown ? "404: unavailable" : `${response.status}: ${body?.detail ?? "unavailable"}`);
      } catch { /* No answer, or half of one. */ }
      finally {
        clearTimeout(beside);
        open--;
      }
      if (refused) settle();
      else if (!done) setTimeout(() => void attempt(), wait);
    };
    void attempt();
  });
}

if (typeof location !== "undefined" && typeof sessionStorage !== "undefined") {
  const token = location.pathname === "/connect" ? new URLSearchParams(location.hash.slice(1)).get("c") : null;
  if (token && /^v[12]\.[A-Za-z0-9_.-]{40,200}$/.test(token)) void claimCode(token, location.hash).catch(() => {});
  else if (held) void claimCode(held.token).catch(() => {});
  // A part of the app that got lost leaves the page empty for good. What arrived is kept, so load again.
  const again = () => {
    if (!heldLink() || document.querySelector("#root > *")) return;
    setTimeout(() => { if (heldLink() && !document.querySelector("#root > *")) location.reload(); }, 2_000);
  };
  addEventListener("error", (event) => { if (event.target instanceof HTMLScriptElement || event.target instanceof HTMLLinkElement) again(); }, true);
  addEventListener("vite:preloadError", again);
}
