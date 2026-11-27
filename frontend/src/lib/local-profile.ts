/**
 * The local profile of someone using SocialHub without an account: a chosen username and the
 * record of accepting the Terms of Use and Privacy Policy. Both live only in this browser
 * (localStorage) and exist before any device key: the core creates the identity only after
 * `requireLocalProfile` resolved. Local usernames need not be unique; signup checks that.
 * The Apple app keeps the same record in UserDefaults (`LocalProfileStore.swift`).
 */
import { observable } from "./store";

/** Bump a version when the document changes; an older stored version asks again. */
export const LEGAL_VERSIONS = { terms: "2026-11-27-r2-draft", privacy: "2026-11-27-r2-draft" } as const;

export interface Consent {
  acceptedAt: string;
  terms: string;
  privacy: string;
}
export type ProfileReason = "profile" | "share" | "connect" | "chat" | "contact";

const PROFILE_KEY = "socialhub-local-profile";
const CONSENT_KEY = "socialhub-consent";

function read<T>(key: string): T | null {
  try {
    const raw = localStorage.getItem(key);
    return raw ? (JSON.parse(raw) as T) : null;
  } catch {
    return null;
  }
}
function write(key: string, value: unknown) {
  try {
    localStorage.setItem(key, JSON.stringify(value));
  } catch {
    /* Private mode: the profile still works for this page load. */
  }
}

export const localProfile = observable({
  username: (typeof localStorage === "undefined" ? null : read<{ username: string }>(PROFILE_KEY))?.username ?? "",
  consent: typeof localStorage === "undefined" ? null : read<Consent>(CONSENT_KEY),
  /** Set while the username and consent sheet is open. */
  prompt: null as null | { reason: ProfileReason; renewal: boolean },
});

/** Same rules as account usernames, so a local name can be kept when signing up. */
export function usernameProblem(value: string): string {
  if (value.length < 3) return "Use at least 3 characters.";
  if (value.length > 40) return "Use at most 40 characters.";
  if (!/^[a-z]/.test(value)) return "Start with a letter.";
  if (!/^[a-z0-9_]+$/.test(value)) return "Use lowercase letters, numbers and _ only.";
  return "";
}
/** Typing help: lowercase, spaces and dashes become underscores, other characters drop. */
export const normalizeUsername = (value: string) =>
  value.toLowerCase().replace(/[\s-]+/g, "_").replace(/[^a-z0-9_]/g, "").slice(0, 40);

export const consentCurrent = (consent = localProfile.consent) =>
  !!consent && consent.terms === LEGAL_VERSIONS.terms && consent.privacy === LEGAL_VERSIONS.privacy;
export const hasLocalProfile = () => !!localProfile.username && consentCurrent();

let waiting: { resolve: () => void; reject: (error: Error) => void }[] = [];

/**
 * Resolves once a username exists and the current documents are accepted. Opens the sheet
 * when needed; rejects with `profile_required` if it is dismissed.
 */
export function requireLocalProfile(reason: ProfileReason): Promise<void> {
  if (hasLocalProfile()) return Promise.resolve();
  localProfile.prompt ??= { reason, renewal: !!localProfile.username && !!localProfile.consent };
  return new Promise((resolve, reject) => waiting.push({ resolve, reject }));
}

export function acceptLocalProfile(username: string, now = new Date()) {
  const consent: Consent = { acceptedAt: now.toISOString(), ...LEGAL_VERSIONS };
  localProfile.username = username;
  localProfile.consent = consent;
  write(PROFILE_KEY, { username });
  write(CONSENT_KEY, consent);
  localProfile.prompt = null;
  const done = waiting;
  waiting = [];
  for (const { resolve } of done) resolve();
}
export function dismissLocalProfile() {
  localProfile.prompt = null;
  const done = waiting;
  waiting = [];
  for (const { reject } of done) reject(new Error("profile_required"));
}
/** A renamed local profile (or the account username after signup). */
export function setLocalUsername(username: string) {
  localProfile.username = username;
  write(PROFILE_KEY, { username });
}
/** Clearing browser data removes both; used by tests and sign-out of a guest. */
export function forgetLocalProfile() {
  localProfile.username = "";
  localProfile.consent = null;
  try {
    localStorage.removeItem(PROFILE_KEY);
    localStorage.removeItem(CONSENT_KEY);
  } catch {
    /* Nothing stored. */
  }
}
