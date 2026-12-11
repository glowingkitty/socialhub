import { firstGraphemes, wellFormed } from "./unicode";
/**
 * Platform detection for scanned or pasted contact links (UI prototype only).
 *
 * The scanned text is always kept exactly as scanned in `raw`; everything else
 * is derived for display and for opening the native app. No lookups happen:
 * opaque codes (WhatsApp `wa.me/qr/…`, Signal `#eu/…`, Telegram contact
 * tokens) never yield a phone number or username.
 *
 * The Signal rule mirrors the Rust core prototype (`signal_contact` in
 * crates/socialhub-client-core/src/contacts.rs). Production parsing belongs in
 * the shared Rust core and should replace this module through WASM later.
 */
import type { ContactPlatform, LinkedAccount } from "./types";
/*
 * The fixed labels, notes and typing errors below are canonical English (labels and notes are
 * saved with the account and match the Apple kit). The UI shows them in its language through
 * `linkText` (components/PlatformIcon.tsx). This module stays free of the i18n runtime so the
 * unit specs can load it in Node.
 */

export interface ParsedContactLink {
  platform: ContactPlatform;
  /** What the link points to, e.g. profile, phone, qr, username-link, invite. */
  kind: string;
  /** Exactly the scanned / pasted / typed text. */
  raw: string;
  /** Safe https/tel/mailto link that opens the app or site; null for plain text. */
  href: string | null;
  handle?: string;
  phone?: string;
  /** Short human value: "@marco.makes", "+49 151…", "Opaque QR code". */
  label: string;
  /** Limits worth knowing before saving, e.g. "Group invite, not a person". */
  note?: string;
}

export const platformInfo: Record<
  ContactPlatform,
  { name: string; monogram: string; icon?: string }
> = {
  instagram: {
    name: "Instagram",
    monogram: "IG",
    icon: "/figma/profile-share-group51.svg",
  },
  whatsapp: { name: "WhatsApp", monogram: "WA" },
  signal: {
    name: "Signal",
    monogram: "S",
    icon: "/figma/profile-share-group50.svg",
  },
  telegram: { name: "Telegram", monogram: "TG" },
  linkedin: { name: "LinkedIn", monogram: "in" },
  tiktok: { name: "TikTok", monogram: "TT" },
  bluesky: { name: "Bluesky", monogram: "BS" },
  mastodon: { name: "Mastodon", monogram: "M" },
  // "Link" and "Text" are shown through `platformName` (components/PlatformIcon.tsx).
  link: { name: "Link", monogram: "↗" }, // i18n-ignore
  text: { name: "Text", monogram: "Aa" }, // i18n-ignore
};

const SAFE_SCHEMES = new Set(["http:", "https:", "tel:", "mailto:", "sms:"]);
const MAX_LENGTH = 3000;
const INSTAGRAM_HOSTS = new Set([
  "instagram.com",
  "www.instagram.com",
  "m.instagram.com",
  "instagr.am",
  "www.instagr.am",
]);
const INSTAGRAM_RESERVED = new Set([
  "p", "reel", "reels", "tv", "explore", "accounts", "direct", "about",
  "legal", "developer", "web", "s", "share", "stories", "challenge", "emails",
  "privacy", "session", "ar", "qr", "oauth", "api", "static", "graphql",
]);
const INSTAGRAM_USERNAME = /^[A-Za-z0-9._]{1,30}$/;
const WHATSAPP_HOSTS = new Set([
  "wa.me",
  "www.wa.me",
  "api.whatsapp.com",
  "whatsapp.com",
  "www.whatsapp.com",
  "web.whatsapp.com",
]);
const TELEGRAM_HOSTS = new Set([
  "t.me",
  "www.t.me",
  "telegram.me",
  "www.telegram.me",
  "telegram.dog",
  "www.telegram.dog",
]);
const TELEGRAM_RESERVED = new Set([
  "joinchat", "addstickers", "addemoji", "addtheme", "addlist", "setlanguage",
  "share", "proxy", "socks", "c", "s", "iv", "bg", "login", "confirmphone",
  "invoice", "boost", "contact", "m", "giftcode", "nft", "k", "a", "z",
]);
const TELEGRAM_USERNAME = /^[A-Za-z][A-Za-z0-9_]{3,31}$/;
const LINKEDIN_HOST = /^(?:(?:www|[a-z]{2})\.)?linkedin\.com$/;
const TIKTOK_HOSTS = new Set(["tiktok.com", "www.tiktok.com", "m.tiktok.com"]);
const BLUESKY_HANDLE = /^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z](?:[a-z0-9-]{0,61}[a-z0-9])?$/i;
const MASTODON_NAME = /^[a-z0-9_]{1,30}$/i;
const OTHER_AT_PROFILE_DOMAINS = ["youtube.com", "threads.net", "threads.com", "tiktok.com", "medium.com"];
const PHONE_DIGITS = /^\d{6,15}$/;

function digitsToPhone(value: string): string | undefined {
  const digits = value.replace(/^\+/, "");
  return PHONE_DIGITS.test(digits) ? `+${digits}` : undefined;
}

const KNOWN_HOSTS = new Set([
  ...INSTAGRAM_HOSTS, "ig.me", ...WHATSAPP_HOSTS, "chat.whatsapp.com",
  "signal.me", "signal.group", ...TELEGRAM_HOSTS,
]);

/**
 * Parse as a URL. Scheme-less text counts only for known platform hosts, a
 * leading www. or a path ("instagram.com/x", "example.org/me"), so a typed
 * handle such as "marco.makes" stays a handle.
 */
function toUrl(text: string): URL | null {
  const value = text.trim();
  if (!value || /\s/.test(value)) return null;
  try {
    if (/^[a-z][a-z0-9+.-]*:/i.test(value) && !/^[\w-]+(\.[\w-]+)+:\d/.test(value))
      return new URL(value);
    const host = value.match(/^([\w-]+(?:\.[\w-]+)+)(?::\d+)?([/?#]|$)/);
    if (
      host &&
      (KNOWN_HOSTS.has(host[1].toLowerCase()) ||
        /\.t\.me$/i.test(host[1]) ||
        /^www\./i.test(host[1]) ||
        (host[2] && value.length > host[0].length))
    )
      return new URL(`https://${value}`);
  } catch {
    return null;
  }
  return null;
}

function segments(url: URL) {
  return url.pathname
    .split("/")
    .filter(Boolean)
    .map((part) => {
      try {
        return decodeURIComponent(part);
      } catch {
        return part;
      }
    });
}

function result(
  raw: string,
  platform: ContactPlatform,
  kind: string,
  href: string | null,
  label: string,
  extra: Partial<ParsedContactLink> = {},
): ParsedContactLink {
  return { platform, kind, raw, href, label, ...extra };
}

const socialProfilePlatforms = {
  "linkedin-profile": "linkedin",
  "tiktok-profile": "tiktok",
  "bluesky-profile": "bluesky",
  "mastodon-profile": "mastodon",
} as const;
type SocialProfileKind = keyof typeof socialProfilePlatforms;

/** Keep the encrypted account readable by versions that only know generic links. */
export function socialProfilePlatform(kind: string): ContactPlatform | undefined {
  return Object.hasOwn(socialProfilePlatforms, kind) ? socialProfilePlatforms[kind as SocialProfileKind] : undefined;
}

function socialProfile(raw: string, url: URL): ParsedContactLink | null {
  if (!/^https?:$/.test(url.protocol) || url.username || url.password || url.port) return null;
  const [first, second, extra] = segments(url);
  const host = url.hostname;
  function profile(kind: SocialProfileKind, href: string, handle: string, label = `@${handle}`) {
    return result(raw, socialProfilePlatforms[kind], kind, href, label, { handle });
  }
  if (LINKEDIN_HOST.test(host) && first === "in" && second && !extra && /^[a-z0-9-]{1,100}$/i.test(second)) {
    return profile("linkedin-profile", `https://www.linkedin.com/in/${second}/`, second, second);
  }
  if (TIKTOK_HOSTS.has(host) && first && !second && /^@[a-z0-9._]{1,24}$/i.test(first) && !first.endsWith(".")) {
    return profile("tiktok-profile", `https://www.tiktok.com/${first}`, first.slice(1));
  }
  if (host === "bsky.app" && first === "profile" && second && !extra) {
    if (/^did:plc:[a-z2-7]{24}$/.test(second))
      return profile("bluesky-profile", `https://bsky.app/profile/${second}`, second, "Bluesky profile"); // i18n-ignore: canonical text, shown through linkText()
    if (second.length <= 199 && BLUESKY_HANDLE.test(second)) {
      const handle = second.toLowerCase();
      return profile("bluesky-profile", `https://bsky.app/profile/${handle}`, handle);
    }
  }
  // Mastodon servers share a profile URL shape across their own domains. Other apps use /@ too.
  if (url.protocol === "https:" && first?.startsWith("@") && !second) {
    return mastodonProfile(raw, first.slice(1), host);
  }
  return null;
}

function mastodonProfile(raw: string, name: string, host: string): ParsedContactLink | null {
  host = host.toLowerCase();
  if (!MASTODON_NAME.test(name) || !BLUESKY_HANDLE.test(host) || name.length + host.length > 198) return null;
  if (OTHER_AT_PROFILE_DOMAINS.some((domain) => host === domain || host.endsWith(`.${domain}`))) return null;
  const identity = `${name.toLowerCase()}@${host}`;
  return result(raw, "mastodon", "mastodon-profile", `https://${host}/@${name}`, `@${identity}`, {
    handle: identity,
  });
}

function instagram(raw: string, url: URL): ParsedContactLink | null {
  const host = url.hostname.toLowerCase();
  if (url.protocol === "instagram:") {
    const username = url.searchParams.get("username") ?? "";
    if (url.hostname === "user" && INSTAGRAM_USERNAME.test(username))
      return profile(raw, username);
    return result(raw, "instagram", "app-link", null, "Instagram app link", { // i18n-ignore: canonical text, shown through linkText()
      note: "This app-only link can't be opened from the browser.", // i18n-ignore: canonical text, shown through linkText()
    });
  }
  if (host === "ig.me") {
    const [first, second] = segments(url);
    const username = first === "m" ? second : first;
    if (username && first !== "j" && INSTAGRAM_USERNAME.test(username))
      return profile(raw, username);
    return result(raw, "instagram", first === "j" ? "invite" : "link", url.href, "Instagram link", { // i18n-ignore: canonical text, shown through linkText()
      note: first === "j" ? "Group chat invite, not a person." : undefined,
    });
  }
  if (!INSTAGRAM_HOSTS.has(host) || !/^https?:$/.test(url.protocol)) return null;
  const parts = segments(url);
  let username = parts[0];
  if (username === "_u") username = parts[1];
  else if (username === "stories" && parts[1] !== "highlights") username = parts[1];
  else if (INSTAGRAM_RESERVED.has(username?.toLowerCase() ?? "")) username = "";
  if (username && INSTAGRAM_USERNAME.test(username)) return profile(raw, username);
  const kind = parts[0] === "share" ? "share" : parts[0] ? "post" : "link";
  return result(raw, "instagram", kind, url.href, kind === "share" ? "Instagram share link" : "Instagram link", { // i18n-ignore: canonical text, shown through linkText()
    note:
      kind === "share"
        ? "Opaque share link: it doesn't reveal the username."
        : kind === "post"
          ? "Links to a post, not a profile."
          : undefined,
  });

  function profile(raw: string, name: string) {
    return result(raw, "instagram", "profile", `https://www.instagram.com/${name}/`, `@${name}`, {
      handle: name,
    });
  }
}

function whatsapp(raw: string, url: URL): ParsedContactLink | null {
  const host = url.hostname.toLowerCase();
  const phoneResult = (phone: string, kind = "phone") =>
    result(raw, "whatsapp", kind, `https://wa.me/${phone.slice(1)}`, phone, { phone });
  if (url.protocol === "whatsapp:") {
    const phone = digitsToPhone(url.searchParams.get("phone") ?? "");
    return phone
      ? phoneResult(phone)
      : result(raw, "whatsapp", "app-link", null, "WhatsApp app link", { // i18n-ignore: canonical text, shown through linkText()
          note: "This app-only link can't be opened from the browser.", // i18n-ignore: canonical text, shown through linkText()
        });
  }
  if (!/^https?:$/.test(url.protocol)) return null;
  if (host === "chat.whatsapp.com")
    return result(raw, "whatsapp", "group", url.href, "Group invite", { // i18n-ignore: canonical text, shown through linkText()
      note: "Group invite, not a person.", // i18n-ignore: canonical text, shown through linkText()
    });
  if (!WHATSAPP_HOSTS.has(host)) return null;
  const parts = segments(url);
  if (host.endsWith("wa.me")) {
    if (parts[0] === "qr" && parts[1])
      return result(raw, "whatsapp", "qr", url.href, "Opaque QR code", { // i18n-ignore: canonical text, shown through linkText()
        note: "Contains no phone number. It stops working if they reset their WhatsApp QR code.", // i18n-ignore: canonical text, shown through linkText()
      });
    if (parts[0] === "message" && parts[1])
      return result(raw, "whatsapp", "business", url.href, "Business message link", { // i18n-ignore: canonical text, shown through linkText()
        note: "Opaque business link: no phone number.", // i18n-ignore: canonical text, shown through linkText()
      });
    if (parts[0] === "c" && parts[1]) {
      const phone = digitsToPhone(parts[1]);
      if (phone) return phoneResult(phone, "catalog");
    }
    const phone = parts[0] && digitsToPhone(parts[0]);
    if (phone) return phoneResult(phone);
  }
  if (!parts[0] || parts[0] === "send") {
    const phone = digitsToPhone(url.searchParams.get("phone") ?? "");
    if (phone) return phoneResult(phone);
  }
  if (parts[0] === "channel")
    return result(raw, "whatsapp", "channel", url.href, "Channel", { // i18n-ignore: canonical text, shown through linkText()
      note: "Links to a channel, not a person.", // i18n-ignore: canonical text, shown through linkText()
    });
  return result(raw, "whatsapp", "link", url.href, "WhatsApp link"); // i18n-ignore: canonical text, shown through linkText()
}

/** Same acceptance rule as the Rust core's import-signal. */
export function isCoreSignalLink(raw: string): boolean {
  const link = raw.trim();
  let parsed: URL;
  try {
    parsed = new URL(link);
  } catch {
    return false;
  }
  const authority = link.split("://")[1]?.split(/[/?#]/)[0] ?? "";
  return (
    parsed.protocol === "https:" &&
    parsed.hostname === "signal.me" &&
    !parsed.username &&
    !parsed.password &&
    !parsed.port &&
    !(authority.split("@").pop() ?? "").includes(":") &&
    parsed.hash.length > 1 &&
    link.length <= MAX_LENGTH
  );
}

/** A signal.me link as Signal shares it (`https://signal.me/…`): a pasted link without a scheme,
 * with `http://` or with Signal's app scheme `sgnl://` means the same link (core `signal_https`). */
export function signalHttps(raw: string): string {
  const link = raw.trim();
  const lower = link.toLowerCase();
  for (const prefix of ["sgnl://", "http://"]) if (lower.startsWith(prefix)) return `https://${link.slice(prefix.length)}`;
  if (lower.startsWith("signal.me/") || lower.startsWith("signal.me#")) return `https://${link}`;
  return link;
}

function signal(raw: string, url: URL): ParsedContactLink | null {
  const host = url.hostname.toLowerCase();
  if (host === "signal.group" && url.protocol === "https:")
    return result(raw, "signal", "group", url.href, "Group link", { // i18n-ignore: canonical text, shown through linkText()
      note: "Group link, not a person.", // i18n-ignore: canonical text, shown through linkText()
    });
  if (host !== "signal.me") return null;
  const link = signalHttps(raw);
  if (!isCoreSignalLink(link))
    return result(raw, "link", "url", SAFE_SCHEMES.has(url.protocol) ? url.href : null, url.hostname, {
      note: "Doesn't match Signal's https://signal.me/#… link format, so it's saved as a plain link.", // i18n-ignore: canonical text, shown through linkText()
    });
  const fragment = url.hash.slice(1);
  const href = link;
  if (fragment.startsWith("p/")) {
    const number = fragment.slice(2);
    if (/^\+\d+$/.test(number))
      return result(raw, "signal", "phone", href, number, { phone: number });
  }
  if (fragment.startsWith("eu/"))
    return result(raw, "signal", "username-link", href, "Username link", { // i18n-ignore: canonical text, shown through linkText()
      note: "Encrypted username link: it doesn't reveal the username or phone number. It stops working if they reset it.", // i18n-ignore: canonical text, shown through linkText()
    });
  return result(raw, "signal", "link", href, "Signal link", { // i18n-ignore: canonical text, shown through linkText()
    note: "Opaque Signal link.", // i18n-ignore: canonical text, shown through linkText()
  });
}

function telegram(raw: string, url: URL): ParsedContactLink | null {
  const host = url.hostname.toLowerCase();
  const username = (name: string, kind = "profile") =>
    result(raw, "telegram", kind, `https://t.me/${name}`, `@${name}`, { handle: name });
  const phone = (value: string) =>
    result(raw, "telegram", "phone", `https://t.me/${value}`, value, { phone: value });
  const invite = () =>
    result(raw, "telegram", "invite", url.protocol === "tg:" ? null : url.href, "Invite link", { // i18n-ignore: canonical text, shown through linkText()
      note: "Group or channel invite, not a person.", // i18n-ignore: canonical text, shown through linkText()
    });
  const token = () =>
    result(raw, "telegram", "contact-token", url.protocol === "tg:" ? null : url.href, "Temporary profile link", { // i18n-ignore: canonical text, shown through linkText()
      note: "Temporary link: Telegram lets it expire, and it doesn't reveal the username.", // i18n-ignore: canonical text, shown through linkText()
    });
  if (url.protocol === "tg:") {
    const domain = url.searchParams.get("domain") ?? "";
    const number = digitsToPhone(url.searchParams.get("phone") ?? "");
    if (host === "resolve" && TELEGRAM_USERNAME.test(domain)) return username(domain);
    if (host === "resolve" && number) return phone(number);
    if (host === "contact") return token();
    if (host === "join") return invite();
    return result(raw, "telegram", "app-link", null, "Telegram app link", { // i18n-ignore: canonical text, shown through linkText()
      note: "This app-only link can't be opened from the browser.", // i18n-ignore: canonical text, shown through linkText()
    });
  }
  if (!/^https?:$/.test(url.protocol)) return null;
  const subdomain = host.match(/^([a-z0-9_]+)\.t\.me$/i)?.[1];
  if (subdomain && subdomain !== "www" && TELEGRAM_USERNAME.test(subdomain))
    return username(subdomain);
  if (!TELEGRAM_HOSTS.has(host)) return null;
  const [first = "", second] = segments(url);
  if (first.startsWith("+")) {
    const number = digitsToPhone(first);
    return number ? phone(number) : invite();
  }
  if (first === "joinchat") return invite();
  if (first === "contact" && second) return token();
  if (first === "s" && second && TELEGRAM_USERNAME.test(second))
    return username(second, "channel");
  if (!TELEGRAM_RESERVED.has(first.toLowerCase()) && TELEGRAM_USERNAME.test(first))
    return second && /^\d+$/.test(second)
      ? { ...username(first, "post"), note: "Links to a message; saved as its sender's or channel's username." } // i18n-ignore: canonical text, shown through linkText()
      : username(first);
  return result(raw, "telegram", "link", url.href, "Telegram link"); // i18n-ignore: canonical text, shown through linkText()
}

/** Detect the platform of scanned or pasted text. Returns null for empty input. */
export function parseContactLink(raw: string): ParsedContactLink | null {
  raw = wellFormed(raw);
  const value = raw.trim();
  if (!value) return null;
  if (value.length > MAX_LENGTH)
    return result(raw, "text", "text", null, `${firstGraphemes(value, 60).join("")}…`, {
      note: "Very long text; saved as plain text.", // i18n-ignore: canonical text, shown through linkText()
    });
  // Signal's app scheme (`sgnl://signal.me/…`) is read as its https link.
  const url = toUrl(/^sgnl:\/\/signal\.me[/#]/i.test(value) ? signalHttps(value) : value);
  if (url) {
    const parsed =
      instagram(raw, url) ?? whatsapp(raw, url) ?? signal(raw, url) ?? telegram(raw, url) ?? socialProfile(raw, url);
    if (parsed) return parsed;
    if (SAFE_SCHEMES.has(url.protocol)) {
      const label =
        url.protocol === "tel:" || url.protocol === "mailto:" || url.protocol === "sms:"
          ? decodeURIComponent(url.pathname)
          : `${url.hostname}${url.pathname === "/" ? "" : url.pathname}`;
      return result(raw, "link", url.protocol.replace(":", ""), url.href, label);
    }
    return result(raw, "text", "text", null, firstGraphemes(value, 80).join(""), {
      note: `Unsupported ${url.protocol.replace(":", "")}: link; saved as text, not as a link.`, // i18n-ignore: canonical text, shown through linkText()
    });
  }
  return result(raw, "text", "text", null, value.length > 80 ? `${firstGraphemes(value, 80).join("")}…` : value);
}

export type TypedPlatform = "instagram" | "telegram" | "whatsapp" | "signal" | "bluesky" | "mastodon";

/** Turn a typed handle or phone number into an account for the chosen platform. */
export function typedAccount(
  platform: TypedPlatform,
  typed: string,
): ParsedContactLink | { error: string } {
  const value = typed.trim();
  const name = value.replace(/^@/, "");
  const compactPhone = value.replace(/[\s().-]/g, "").replace(/^00/, "+");
  const phone = compactPhone.startsWith("+") ? digitsToPhone(compactPhone) : undefined;
  if (!value) return { error: "Type a username or phone number." }; // i18n-ignore: canonical text, shown through linkText()
  if (platform === "bluesky") {
    const url = BLUESKY_HANDLE.test(name) ? toUrl(`https://bsky.app/profile/${name}`) : toUrl(value);
    const parsed = url && socialProfile(typed, url);
    return parsed?.platform === "bluesky" ? parsed : { error: "Enter a Bluesky handle or profile link, e.g. @name.bsky.social." }; // i18n-ignore: canonical text, shown through linkText()
  }
  if (platform === "mastodon") {
    const url = toUrl(value);
    const parts = name.split("@");
    const parsed = url ? socialProfile(typed, url) : parts.length === 2 ? mastodonProfile(typed, parts[0], parts[1]) : null;
    return parsed?.platform === "mastodon" ? parsed : { error: "Enter a Mastodon address or profile link, e.g. @name@mastodon.social." }; // i18n-ignore: canonical text, shown through linkText()
  }
  if (platform === "instagram") {
    if (!INSTAGRAM_USERNAME.test(name))
      return { error: "Instagram usernames use letters, numbers, dots and underscores (max 30)." }; // i18n-ignore: canonical text, shown through linkText()
    return result(typed, "instagram", "profile", `https://www.instagram.com/${name}/`, `@${name}`, { handle: name });
  }
  if (platform === "telegram") {
    if (phone) return result(typed, "telegram", "phone", `https://t.me/${phone}`, phone, { phone });
    if (!TELEGRAM_USERNAME.test(name))
      return { error: "Telegram usernames start with a letter and have 4–32 letters, numbers or underscores." }; // i18n-ignore: canonical text, shown through linkText()
    return result(typed, "telegram", "profile", `https://t.me/${name}`, `@${name}`, { handle: name });
  }
  if (platform === "whatsapp") {
    if (!phone) return { error: "Type the WhatsApp number with its country code, e.g. +49 151 2345678." }; // i18n-ignore: canonical text, shown through linkText()
    return result(typed, "whatsapp", "phone", `https://wa.me/${phone.slice(1)}`, phone, { phone });
  }
  if (phone)
    return result(typed, "signal", "phone", `https://signal.me/#p/${phone}`, phone, { phone });
  if (!/^[A-Za-z_][A-Za-z0-9_]{2,31}\.\d{2,9}$/.test(name))
    return { error: "Signal usernames look like name.42, or type a phone number with its country code." }; // i18n-ignore: canonical text, shown through linkText()
  return result(typed, "signal", "username", null, name, {
    handle: name,
    note: "Signal has no public link for a typed username; search it in Signal.", // i18n-ignore: canonical text, shown through linkText()
  });
}

/** True when the text looks like a handle or number someone typed rather than a link. */
export function looksTyped(text: string) {
  const value = text.trim();
  return !!value && !toUrl(value) && /^[@+]?[\w.\s()-]{2,40}$/.test(value);
}

/** Two accounts are the same person-link when their raw text or platform identity matches. */
export function sameAccount(a: Pick<LinkedAccount, "raw" | "platform" | "handle" | "phone">, b: Pick<LinkedAccount, "raw" | "platform" | "handle" | "phone">) {
  if (a.raw.trim() === b.raw.trim()) return true;
  if (a.platform !== b.platform) return false;
  if (a.handle && b.handle) return a.handle.toLowerCase() === b.handle.toLowerCase();
  return !!a.phone && a.phone === b.phone;
}
