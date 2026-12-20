/**
 * Short share links (`/s/<code>`): one readable code per space, event, post or profile.
 *
 *   POST /short-links {kind, id}   (signed in)  -> {code}
 *   GET  /short-links/{code}       (public)     -> {kind, id}
 *
 * A code is 3 to 15 lowercase letters, digits or hyphens: a readable slug for public spaces and
 * events, a random 10-character code for everything else. The older private-post links
 * (`/s/<token>#k=<key>`, lib/share-link.ts) have 16 to 64 characters and keep working; the length
 * tells them apart. Old long links (`/?panel=space:<id>#spaces`) keep working too.
 * Apple: `ShortLink` in SocialHubKit.
 */
import { backend } from "./backend";
import { API_URL, REAL_BACKEND } from "./backend/mode";
import { demo } from "./demo";

export type ShortLinkKind = "space" | "event" | "post" | "profile";
export interface ShortLinkTarget { kind: ShortLinkKind; id: string }

const KINDS: readonly string[] = ["space", "event", "post", "profile"];
const CODE = /^[a-z0-9-]{3,15}$/;
const SHORT_PATH = /^\/s\/([a-z0-9-]{3,15})\/?$/;

/** A person as the profile link names them (`/u/<id>`): the account id, or `~<id>` for a sample person. */
export const profileLinkId = (personId: string) => personId.startsWith("acct:") ? personId.slice(5) : `~${personId}`;

export const isShortCode = (code: string) => CODE.test(code);

/** The code of a `/s/<code>` path, or null (a private-post token is longer and is not one). */
export function shortLinkPath(pathname: string): string | null {
  return SHORT_PATH.exec(pathname)?.[1] ?? null;
}

export const shortLinkUrl = (code: string, origin = location.origin) => new URL(`/s/${code}`, origin).href;

/** A link as shown to read out or type: no scheme (`socialhub.example.org/s/xhain`). */
export const displayLink = (url: string) => url.replace(/^https?:\/\//, "");

/** The long link of an item: what the short link opens (and what older links still are). */
export function longLinkFor(kind: "space" | "event" | "project", id: string, origin = location.origin): URL {
  const link = new URL("/", origin);
  link.searchParams.set("panel", `${kind}:${id}`);
  if (kind !== "project") link.hash = `${kind}s`;
  return link;
}

/** Where a resolved short link goes: exactly what the long link opens. */
export function longPathFor(target: ShortLinkTarget): string {
  if (target.kind === "post") return `/p/${encodeURIComponent(target.id)}`;
  if (target.kind === "profile") return `/u/${encodeURIComponent(target.id)}`;
  const link = longLinkFor(target.kind, target.id, "https://example.org");
  return `${link.pathname}${link.search}${link.hash}`;
}

const made = new Map<string, Promise<string>>();

/** The short link (full URL) of an item; made once per item and remembered. */
export function shortLinkFor(kind: ShortLinkKind, id: string): Promise<string> {
  const key = `${kind}:${id}`;
  let pending = made.get(key);
  if (!pending) {
    const create = backend().shortLinks?.create;
    pending = create ? create(kind, id).then(shortLinkUrl) : Promise.reject(new Error("short_links_unavailable"));
    made.set(key, pending);
    pending.catch(() => made.delete(key));
  }
  return pending;
}

/** The public lookup (no account needed). */
export async function fetchShortLink(code: string, fetcher: typeof fetch = fetch): Promise<ShortLinkTarget | null> {
  if (!CODE.test(code)) return null;
  const response = await fetcher(`${API_URL}/short-links/${encodeURIComponent(code)}`);
  if (response.status === 404) return null;
  if (!response.ok) throw new Error(`short_link_${response.status}`);
  const body = await response.json() as Partial<ShortLinkTarget>;
  return body.id && body.kind && KINDS.includes(body.kind) ? { kind: body.kind, id: body.id } : null;
}

/** Demo: a deterministic code, so the sample app shows a short link without a server. */
export function demoShortCode(kind: ShortLinkKind, id: string): string {
  const slug = id.toLowerCase().replace(/[^a-z0-9]+/g, "-").replace(/^-+|-+$/g, "").slice(0, 15).replace(/-+$/, "");
  if ((kind === "space" || kind === "event") && slug.length >= 3) return slug;
  let hash = 2166136261;
  for (const ch of `${kind}:${id}`) hash = Math.imul(hash ^ ch.charCodeAt(0), 16777619) >>> 0;
  let code = "";
  for (let i = 0; i < 10; i++) {
    code += "abcdefghjkmnpqrstuvwxyz23456789"[hash % 31];
    hash = Math.imul(hash ^ (hash >>> 13), 1274126177) >>> 0;
  }
  return code;
}

/** Demo lookup over the sample data in this browser. */
export function demoResolveShortLink(code: string): ShortLinkTarget | null {
  const match = (kind: ShortLinkKind, id: string) => demoShortCode(kind, id) === code ? { kind, id } : null;
  for (const space of demo.spaces) if (!space.dummy && match("space", space.id)) return { kind: "space", id: space.id };
  for (const event of demo.events) if (!event.dummy && match("event", event.id)) return { kind: "event", id: event.id };
  for (const post of demo.posts) if (match("post", post.id)) return { kind: "post", id: post.id };
  for (const person of demo.people) if (!person.dummy && match("profile", profileLinkId(person.id))) return { kind: "profile", id: profileLinkId(person.id) };
  return null;
}

/**
 * First thing on page load (after the demo data is ready): a `/s/<code>` address is replaced by
 * the long address of what it names, so the app opens exactly as for the long link. An unknown
 * code lands on the start page.
 */
export async function openShortLink(location: Location = window.location, history: History = window.history): Promise<void> {
  const code = shortLinkPath(location.pathname);
  if (!code) return;
  let target: ShortLinkTarget | null = null;
  try {
    target = REAL_BACKEND ? await fetchShortLink(code) : demoResolveShortLink(code);
  } catch {
    target = null;
  }
  try {
    history.replaceState(history.state, "", target ? longPathFor(target) : "/");
  } catch {
    /* The address stays; the start page shows. */
  }
}
