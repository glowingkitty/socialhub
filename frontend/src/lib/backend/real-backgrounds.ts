/**
 * Profile backgrounds on the real backend (docs/specs/profile-images.md "Backgrounds"): the own
 * backgrounds, and the one each real person shows to this viewer: a connection's private one
 * (from their peer card, decrypted and verified on this device), else their public one, else
 * none. Card sizes load with the People list; the header size loads when a profile opens.
 */
import { demo } from "../demo";
import { cropFromWire, cropToWire, type BackgroundKind, type ProfileBackground, type WireCrop } from "../profile-backgrounds";
import { core, session } from "./real";
import type { ProfileBackgroundsBackend } from "./types";

const AUTHOR_PREFIX = "acct:";
type Status = {
  public: { version: number; ai: boolean; crop: WireCrop | null } | null;
  private: { key: string; crop: WireCrop; ai: boolean } | null;
};

const own: Record<BackgroundKind, ProfileBackground | null> = { private: null, public: null };
/** People's shown background, keyed by the picture (crops change without a new download). */
const peers = new Map<string, { key: string; kind: BackgroundKind | null; bg: ProfileBackground | null; header: boolean }>();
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

export async function refreshOwnBackgrounds() {
  if (session.phase !== "signed_in") return;
  const account = session.status?.account?.id;
  const status = await core<Status>("profile_background_status", { person: "me" });
  const load = async (kind: BackgroundKind, c: ReturnType<typeof crop>, ai: boolean): Promise<ProfileBackground | null> => {
    const [card, header] = await Promise.all([bytesUrl("me", kind, "card"), bytesUrl("me", kind, "header")]).catch(() => [null, null]);
    return card && header ? { card, header, crop: c, ai } : null;
  };
  const [priv, pub] = await Promise.all([
    status.private ? load("private", crop(status.private.crop), status.private.ai) : null,
    status.public ? load("public", crop(status.public.crop), status.public.ai) : null,
  ]);
  if (session.phase !== "signed_in" || session.status?.account?.id !== account) {
    revoke(priv);
    revoke(pub);
    return;
  }
  setOwn("private", priv);
  setOwn("public", pub);
  applyOwn();
}

/** One real person (`acct:<id>`): their status, and the card size when the picture changed. */
async function refreshOne(personId: string) {
  const id = personId.slice(AUTHOR_PREFIX.length);
  try {
    const status = await core<Status>("profile_background_status", { person: id });
    const kind: BackgroundKind | null = status.private ? "private" : status.public ? "public" : null;
    const key = kind === "private" ? `private:${status.private!.key}` : kind ? `public:${status.public!.version}` : "none";
    const shownCrop = crop(kind === "private" ? status.private!.crop : status.public?.crop);
    const ai = kind === "private" ? status.private!.ai : !!status.public?.ai;
    let entry = peers.get(id);
    // A new picture (or a public reposition, which bumps the version) downloads again; a
    // private reposition only moves the crops.
    if (!entry || entry.key !== key) {
      const card = kind ? await bytesUrl(id, kind, "card").catch(() => null) : null;
      revoke(entry?.bg);
      entry = { key, kind, bg: card ? { card, header: card, crop: shownCrop, ai } : null, header: false };
      peers.set(id, entry);
    } else if (entry.bg) {
      entry.bg = { ...entry.bg, crop: shownCrop, ai };
    }
    const current = demo.people.find((p) => p.id === personId);
    if (!current) return;
    // No background (or it was removed): null shows the default style.
    if (JSON.stringify(current.background ?? null) !== JSON.stringify(entry.bg)) current.background = entry.bg ? { ...entry.bg } : null;
  } catch {
    // Not reachable now: keep what is shown and try again on a later refresh.
  }
}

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
    for (const person of [...demo.people]) {
      if (person.id.startsWith(AUTHOR_PREFIX)) await refreshOne(person.id);
    }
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
  current: (kind) => own[kind],
  async set(kind, { card, header }, c) {
    if (session.phase !== "signed_in") throw new Error("403: account_required");
    const r = await core<{ ai?: boolean }>("profile_background_set", { kind, card: await base64(card), crop: cropToWire(c) }, await header.arrayBuffer());
    const cardUrl = URL.createObjectURL(card);
    const headerUrl = URL.createObjectURL(header);
    urls.add(cardUrl);
    urls.add(headerUrl);
    setOwn(kind, { card: cardUrl, header: headerUrl, crop: c, ai: !!r.ai });
    applyOwn();
    return { ai: !!r.ai };
  },
  async reposition(kind, c) {
    await core("profile_background_crop", { kind, crop: cropToWire(c) });
    const bg = own[kind];
    if (bg) own[kind] = { ...bg, crop: c };
    applyOwn();
  },
  async remove(kind) {
    await core("profile_background_remove", { kind });
    setOwn(kind, null);
    applyOwn();
  },
  loadHeader: (personId) => void loadHeader(personId),
};
