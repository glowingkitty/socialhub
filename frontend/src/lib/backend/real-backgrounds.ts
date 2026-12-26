/**
 * Profile backgrounds on the real backend (docs/specs/profile-images.md "Backgrounds"): the own
 * backgrounds, and the one each real person shows to this viewer: a connection's private one
 * (from their peer card, decrypted and verified on this device), else their public one, else
 * none. Card sizes load with the People list; the header size loads when a profile opens.
 */
import { demo } from "../demo";
import { cropFromWire, cropToWire, type BackgroundKind, type ProfileBackground, type WireCrop } from "../profile-backgrounds";
import { core, notConnectedPerson, session } from "./real";
import { loadingBackground, pendingRetryMs } from "../private-media-loading";
import type { ProfileBackgroundsBackend } from "./types";

const AUTHOR_PREFIX = "acct:";
type Status = {
  public: { version: number; ai: boolean; crop: WireCrop | null } | null;
  private: { key: string; crop: WireCrop; ai: boolean } | null;
  /** A private background exists for this viewer but isn't on this device yet: loading, never the public one. */
  pending?: boolean;
};

const own: Record<BackgroundKind, ProfileBackground | null> = { private: null, public: null };
/** People's shown background, keyed by the picture (crops change without a new download). */
const peers = new Map<string, { key: string; kind: BackgroundKind | null; bg: ProfileBackground | null; header: boolean }>();
/** What the shown own backgrounds are (private key, public version): downloaded again only when changed. */
const ownKeys: Record<BackgroundKind, string | null> = { private: null, public: null };
let ownRetry: ReturnType<typeof setTimeout> | undefined;
let ownRetryAttempt = 0;
let peerRetry: ReturnType<typeof setTimeout> | undefined;
let peerRetryAttempt = 0;
const urls = new Set<string>();

async function bytesUrl(person: string, kind: BackgroundKind, size: "card" | "header") {
  const bytes = await core<ArrayBuffer>("profile_background", { person, kind, size });
  const url = URL.createObjectURL(new Blob([bytes], { type: "image/jpeg" }));
  urls.add(url);
  return url;
}
function revoke(bg: ProfileBackground | null | undefined) {
  for (const url of [bg?.card, bg?.header]) if (url && urls.delete(url)) URL.revokeObjectURL(url);
}
const crop = cropFromWire;

/** Own profile: the private background (what people you've met see), else the public one. */
function applyOwn() {
  if (session.phase !== "signed_in") return;
  demo.me.background = own.private ?? own.public ?? null;
  demo.me.publicBackground = own.public;
}
function setOwn(kind: BackgroundKind, bg: ProfileBackground | null) {
  const old = own[kind];
  if (old && old.header !== bg?.header) revoke(old);
  own[kind] = bg;
}

/**
 * The own backgrounds: after sign-in, every few minutes and on focus (another own device may have
 * replaced them; docs/specs/profile-images.md "Own devices"). Each downloads only when it changed;
 * a private one that is pending or fails shows as loading and is asked for again with backoff,
 * never replaced by the public one.
 */
export async function refreshOwnBackgrounds() {
  if (session.phase !== "signed_in") return;
  const account = session.status?.account?.id;
  const status = await core<Status>("profile_background_status", { person: "me" });
  const load = async (kind: BackgroundKind, c: ReturnType<typeof crop>, ai: boolean): Promise<ProfileBackground | null> => {
    const [card, header] = await Promise.all([bytesUrl("me", kind, "card"), bytesUrl("me", kind, "header")]).catch(() => [null, null]);
    return card && header ? { card, header, crop: c, ai } : null;
  };
  const keys: Record<BackgroundKind, string | null> = {
    private: status.private ? status.private.key : null,
    public: status.public ? String(status.public.version) : null,
  };
  const due = (kind: BackgroundKind) => keys[kind] !== null && (keys[kind] !== ownKeys[kind] || !own[kind] || !!own[kind]?.loading);
  const [priv, pub] = await Promise.all([
    status.private && due("private") ? load("private", crop(status.private.crop), status.private.ai) : undefined,
    status.public && due("public") ? load("public", crop(status.public.crop), status.public.ai) : undefined,
  ]);
  if (session.phase !== "signed_in" || session.status?.account?.id !== account) {
    revoke(priv);
    revoke(pub);
    return;
  }
  let pending = !!status.pending;
  if (!status.private) {
    setOwn("private", pending ? loadingBackground() : null);
    ownKeys.private = null;
  } else if (priv) {
    setOwn("private", priv);
    ownKeys.private = keys.private;
  } else if (priv === null) {
    // It exists but didn't download (yet).
    setOwn("private", loadingBackground());
    ownKeys.private = null;
    pending = true;
  } else if (own.private && !own.private.loading) {
    // Same picture: a reposition only moves the crops.
    own.private = { ...own.private, crop: crop(status.private.crop), ai: status.private.ai };
  }
  if (!status.public) {
    setOwn("public", null);
    ownKeys.public = null;
  } else if (pub) {
    setOwn("public", pub);
    ownKeys.public = keys.public;
  }
  applyOwn();
  if (ownRetry) clearTimeout(ownRetry);
  ownRetry = undefined;
  if (pending) ownRetry = setTimeout(() => void refreshOwnBackgrounds().catch(() => {}), pendingRetryMs(ownRetryAttempt++));
  else ownRetryAttempt = 0;
}

/** Whoever is no longer connected: their private background leaves the screen; the public one follows. */
export function dropFormerBackgrounds() {
  for (const [id, { kind, bg }] of peers) {
    const personId = AUTHOR_PREFIX + id;
    if (kind !== "private" || !notConnectedPerson(personId)) continue;
    const person = demo.people.find((entry) => entry.id === personId);
    if (person) person.background = null;
    revoke(bg);
    // Asked for again until an answer comes.
    peers.set(id, { key: "", kind: null, bg: loadingBackground(), header: false });
  }
}

/** One real person (`acct:<id>`): their status, and the card size when the picture changed. */
async function refreshOne(personId: string) {
  const id = personId.slice(AUTHOR_PREFIX.length);
  try {
    const status = await core<Status>("profile_background_status", { person: id });
    if (notConnectedPerson(personId)) Object.assign(status, { private: null, pending: false });
    // Their newer private background is on its way: loading, never their public one.
    const pending = !status.private && !!status.pending;
    const kind: BackgroundKind | null = status.private ? "private" : pending ? null : status.public ? "public" : null;
    const key = pending ? "pending" : kind === "private" ? `private:${status.private!.key}` : kind ? `public:${status.public!.version}` : "none";
    const shownCrop = crop(kind === "private" ? status.private!.crop : status.public?.crop);
    const ai = kind === "private" ? status.private!.ai : !!status.public?.ai;
    let entry = peers.get(id);
    // A new picture (or a public reposition, which bumps the version) downloads again; a
    // private reposition only moves the crops.
    if (!entry || entry.key !== key || entry.bg?.loading) {
      const card = kind ? await bytesUrl(id, kind, "card").catch(() => null) : null;
      if (kind === "private" && notConnectedPerson(personId)) {
        // Removed while it loaded.
        if (card) URL.revokeObjectURL(card);
        anyPeerPending = true;
        return;
      }
      revoke(entry?.bg);
      // A private background that didn't download is loading too (asked again soon).
      const bg = card ? { card, header: card, crop: shownCrop, ai } : pending || kind === "private" ? loadingBackground() : null;
      entry = { key, kind: card ? kind : null, bg, header: false };
      peers.set(id, entry);
    } else if (entry.bg) {
      entry.bg = { ...entry.bg, crop: shownCrop, ai };
    }
    const current = demo.people.find((p) => p.id === personId);
    if (!current) return;
    if (entry.bg?.loading) anyPeerPending = true;
    // No background (or it was removed): null shows the default style.
    if (JSON.stringify(current.background ?? null) !== JSON.stringify(entry.bg)) current.background = entry.bg ? { ...entry.bg } : null;
  } catch {
    // Not reachable now: keep what is shown and try again on a later refresh.
    if (peers.get(id)?.bg?.loading) anyPeerPending = true;
  }
}

let anyPeerPending = false;
let running: Promise<void> | undefined;
let again = false;
/** Cheap status per real person; the pictures download only when they changed. */
export function refreshPeerBackgrounds(): Promise<void> {
  if (session.phase !== "signed_in" && !session.status?.guest_online) return Promise.resolve();
  if (running) {
    again = true;
    return running;
  }
  running = (async () => {
    anyPeerPending = false;
    for (const person of [...demo.people]) {
      if (person.id.startsWith(AUTHOR_PREFIX)) await refreshOne(person.id);
    }
    if (peerRetry) clearTimeout(peerRetry);
    peerRetry = undefined;
    if (anyPeerPending) peerRetry = setTimeout(() => void refreshPeerBackgrounds(), pendingRetryMs(peerRetryAttempt++));
    else peerRetryAttempt = 0;
  })().finally(() => {
    running = undefined;
    if (again) {
      again = false;
      void refreshPeerBackgrounds();
    }
  });
  return running;
}

/** The sharp header size of a person's background, once their profile opens (the card shows meanwhile). */
async function loadHeader(personId: string) {
  if (!personId.startsWith(AUTHOR_PREFIX)) return;
  if (session.phase !== "signed_in" && !session.status?.guest_online) return;
  const id = personId.slice(AUTHOR_PREFIX.length);
  // Opened before the People refresh reached them (a post's author, a link): ask now.
  await refreshOne(personId);
  const entry = peers.get(id);
  if (!entry?.bg || !entry.kind || entry.header) return;
  entry.header = true;
  try {
    const header = await bytesUrl(id, entry.kind, "header");
    if (peers.get(id) !== entry || !entry.bg) return URL.revokeObjectURL(header);
    entry.bg = { ...entry.bg, header };
    const current = demo.people.find((p) => p.id === personId);
    if (current?.background) current.background = { ...current.background, header };
  } catch {
    entry.header = false;
  }
}

export function forgetBackgrounds() {
  for (const t of [ownRetry, peerRetry]) if (t) clearTimeout(t);
  ownRetry = peerRetry = undefined;
  ownRetryAttempt = peerRetryAttempt = 0;
  ownKeys.private = ownKeys.public = null;
  setOwn("private", null);
  setOwn("public", null);
  for (const entry of peers.values()) revoke(entry.bg);
  peers.clear();
  delete demo.me.background;
  delete demo.me.publicBackground;
}

function base64(blob: Blob) {
  return new Promise<string>((resolve, reject) => {
    const reader = new FileReader();
    reader.onload = () => resolve(String(reader.result).split(",")[1] ?? "");
    reader.onerror = () => reject(new Error("invalid_image"));
    reader.readAsDataURL(blob);
  });
}

export const profileBackgrounds: ProfileBackgroundsBackend = {
  available: () => session.phase === "signed_in",
  // A background still loading is not one the sheet can reposition or remove yet.
  current: (kind) => (own[kind]?.loading ? null : own[kind]),
  async set(kind, { card, header, aiProvenance }, c) {
    if (session.phase !== "signed_in") throw new Error("403: account_required");
    let r: { ai?: boolean };
    if (kind === "private") {
      // Checked for nudity on this device only; the core sends digests and ciphertext.
      const { checkPrivateBackground } = await import("../private-photo/check");
      await checkPrivateBackground(header);
      r = await core<{ ai?: boolean }>("private_profile_background_set_checked", { card: await base64(card), crop: cropToWire(c) }, await header.arrayBuffer());
    } else {
      r = await core<{ ai?: boolean }>("profile_background_set", { kind, card: await base64(card), crop: cropToWire(c), ai_provenance: aiProvenance }, await header.arrayBuffer());
    }
    const cardUrl = URL.createObjectURL(card);
    const headerUrl = URL.createObjectURL(header);
    urls.add(cardUrl);
    urls.add(headerUrl);
    setOwn(kind, { card: cardUrl, header: headerUrl, crop: c, ai: !!r.ai });
    // The key of the uploaded picture is known after the next check (one more download then).
    ownKeys[kind] = null;
    applyOwn();
    return { ai: !!r.ai };
  },
  async remove(kind) {
    await core("profile_background_remove", { kind });
    setOwn(kind, null);
    ownKeys[kind] = null;
    applyOwn();
  },
  loadHeader: (personId) => void loadHeader(personId),
};
