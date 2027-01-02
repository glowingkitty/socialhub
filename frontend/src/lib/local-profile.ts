/**
 * The local profile of someone using SocialHub without an account: their private name (how they
 * introduce themselves, e.g. "Marco") and the record of accepting the Terms of Use and Privacy
 * Policy. Guests have no public username (owner, 30 Nov 2026): the name is sent only inside the
 * end-to-end encrypted private profile and peer cards, never in clear text to the server or in
 * the QR code. The public username is chosen at signup. Both records live in this browser
 * (localStorage) and exist before any device key: the core creates the identity only after
 * `requireLocalProfile` resolved, with this name as its private name. Once the identity exists
 * the core's private profile is the source of truth; edits there update this copy.
 * The Apple app keeps the same record in UserDefaults (`LocalProfileStore.swift`).
 */
import { privatePrefs } from "./secure-store";
import { observable } from "./store";
import { t } from "./i18n";
import { lockdownState } from "./lockdown";

/** Bump a version when the document changes; an older stored version asks again. */
export const LEGAL_VERSIONS = { terms: "2027-01-01-draft", privacy: "2027-01-02-draft" } as const;

export interface Consent {
  acceptedAt: string;
  terms: string;
  privacy: string;
}
/** The action that waits for the sheet, and for whom. */
export interface ProfileAction { name: string; action: "send" | "call" }
export type ProfileReason = "profile" | "share" | "connect" | "chat" | "contact" | "event";
/** `host`: the event has a host in the app who sees the name and picture too; `to`: what the button finishes. */
export interface ProfileDetail { host?: boolean; to?: ProfileAction }

const PROFILE_KEY = "socialhub-local-profile";
const CONSENT_KEY = "socialhub-consent";

/**
 * The stored record. `username` is the account username after signup, or the local username
 * a guest chose before 30 Nov 2026; `name` is the private name.
 */
export interface StoredProfile {
  name?: string;
  username?: string;
}

function read<T>(key: string): T | null {
  try {
    // The private name is kept sealed (lib/secure-store.ts); consent is not personal data.
    const raw = key === PROFILE_KEY ? privatePrefs.get(PROFILE_KEY) : localStorage.getItem(key);
    return raw ? (JSON.parse(raw) as T) : null;
  } catch {
    return null;
  }
}
function write(key: string, value: unknown) {
  try {
    if (key === PROFILE_KEY) privatePrefs.set(PROFILE_KEY, JSON.stringify(value));
    else localStorage.setItem(key, JSON.stringify(value));
  } catch {
    /* Private mode: the profile still works for this page load. */
  }
}

/**
 * Migration (30 Nov 2026): a guest from before private names has only a local username; it
 * becomes their name until they edit it. Nothing is dropped: the username stays stored too
 * (signup offers it as the public username).
 */
export function migrateStoredProfile(stored: StoredProfile | null): { name: string; username: string } {
  const username = typeof stored?.username === "string" ? stored.username : "";
  const name = typeof stored?.name === "string" && stored.name.trim() ? stored.name.trim() : username;
  return { name, username };
}

const stored = migrateStoredProfile(read<StoredProfile>(PROFILE_KEY));

export const localProfile = observable({
  /** The private name (required for a guest identity). */
  name: stored.name,
  /** The account username, or a pre-30-Nov-2026 guest's local username; empty for new guests. */
  username: stored.username,
  consent: typeof localStorage === "undefined" ? null : read<Consent>(CONSENT_KEY),
  /** Set while the name and consent sheet is open. */
  prompt: null as null | { reason: ProfileReason; renewal: boolean; host?: boolean; /** What the button finishes ("Send to Lena"). */ to?: ProfileAction },
  /** The face picture just given, until the private profile has it; never stored here. */
  picture: null as Blob | null,
});
function save() {
  const record: StoredProfile = { name: localProfile.name };
  if (localProfile.username) record.username = localProfile.username;
  write(PROFILE_KEY, record);
}

/** Same rules as account usernames (checked at signup). Never "" (valid) for a bad name, also while loading. */
const problemText = (key: "profile.usernameTooShort" | "profile.usernameTooLong" | "profile.usernameStartLetter" | "profile.usernameCharacters") => t(key) || key;
export function usernameProblem(value: string): string {
  if (value.length < 3) return problemText("profile.usernameTooShort");
  if (value.length > 40) return problemText("profile.usernameTooLong");
  if (!/^[a-z]/.test(value)) return problemText("profile.usernameStartLetter");
  if (!/^[a-z0-9_]+$/.test(value)) return problemText("profile.usernameCharacters");
  return "";
}
/** Typing help: lowercase, spaces and dashes become underscores, other characters drop. */
export const normalizeUsername = (value: string) =>
  value.toLowerCase().replace(/[\s-]+/g, "_").replace(/[^a-z0-9_]/g, "").slice(0, 40);

export const consentCurrent = (consent = localProfile.consent) =>
  !!consent && consent.terms === LEGAL_VERSIONS.terms && consent.privacy === LEGAL_VERSIONS.privacy;
/** Lockdown mode needs no name (docs/specs/lockdown.md LD-2). */
export const hasLocalProfile = () => (!!localProfile.name.trim() || lockdownState.on) && consentCurrent();

let waiting: { resolve: () => void; reject: (error: Error) => void }[] = [];

/**
 * Resolves once a name exists and the current documents are accepted. Opens the sheet when
 * needed; rejects with `profile_required` if it is dismissed.
 */
export function requireLocalProfile(reason: ProfileReason, { host, to }: ProfileDetail = {}): Promise<void> {
  if (hasLocalProfile()) return Promise.resolve();
  localProfile.prompt ??= { reason, host, to, renewal: !!localProfile.name && !!localProfile.consent };
  return new Promise((resolve, reject) => waiting.push({ resolve, reject }));
}

export function acceptLocalProfile(name: string, now = new Date(), picture: Blob | null = null) {
  const consent: Consent = { acceptedAt: now.toISOString(), ...LEGAL_VERSIONS };
  localProfile.name = name.trim();
  localProfile.consent = consent;
  localProfile.picture = picture;
  save();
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
/** The private name changed (Edit profile, signup step 1, or read back from the core). */
export function setLocalName(name: string) {
  if (localProfile.name === name.trim()) return;
  localProfile.name = name.trim();
  save();
}
/** The account username after signup or login. */
export function setLocalUsername(username: string) {
  localProfile.username = username;
  save();
}
/** Clearing browser data removes both; used by tests and sign-out of a guest. */
export function forgetLocalProfile() {
  localProfile.name = "";
  localProfile.username = "";
  localProfile.consent = null;
  try {
    privatePrefs.remove(PROFILE_KEY);
    localStorage.removeItem(CONSENT_KEY);
  } catch {
    /* Nothing stored. */
  }
}
