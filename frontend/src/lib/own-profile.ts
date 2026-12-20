/**
 * Your own About me, edited in place on your profile (owner request, 5 Dec 2026).
 *
 * Two variants of each field:
 * - **For people you've met**: the end-to-end encrypted private profile (`note`, `home_city`,
 *   `accounts`/`phone`/`email`, the private name). Connections and people who scan your QR open
 *   it on their device (docs/specs/private-profile.md).
 * - **Public**: the public profile (`about`, `city`, `links`, the public display name). Everyone
 *   sees it; the text is checked against the community guidelines before it is saved.
 *
 * Saves are queued, so two fields saved at once never overwrite each other (each save reads the
 * current profile first). The fixtures demo keeps the same shape in this browser.
 */
import { privatePrefs } from "./secure-store";
import { backend, REAL_BACKEND } from "./backend";
import type { PublicLink, PublicProfileFields, SharedProfile } from "./backend/types";
import { demo, saveDemo } from "./demo";
import { applyPublicProfile, ownPublic } from "./public-directory";
import type { MessengerEntry, MessengerField } from "./private-messengers";

/** Lengths: the private text fits the private profile easily; the public one is shorter. */
export const PRIVATE_ABOUT_MAX = 1000;
export const PUBLIC_ABOUT_MAX = 500;
export const CITY_MAX = 80;

export interface OwnProfileApi {
  shared(): Promise<SharedProfile>;
  updateShared(change: (current: SharedProfile) => SharedProfile): Promise<SharedProfile>;
  setPrivateName(name: string): Promise<void>;
  /** Accounts only: guests have no public profile. */
  publicFields?(): Promise<PublicProfileFields>;
  updatePublic?(change: Partial<PublicProfileFields>): Promise<PublicProfileFields>;
}

let queue: Promise<unknown> = Promise.resolve();
function serial<T>(task: () => Promise<T>): Promise<T> {
  const run = queue.then(task, task);
  queue = run.catch(() => undefined);
  return run;
}

/** After a private save: what your own profile page shows. */
function applyShared(shared: SharedProfile) {
  demo.me.privateAbout = shared.note?.trim() || undefined;
  demo.me.privateHomeCity = shared.home_city?.name?.trim() || undefined;
}

const DEMO_KEY = "socialhub.demoOwnProfile";
interface DemoOwn { shared: SharedProfile; public: PublicProfileFields }
function demoLoad(): DemoOwn {
  try {
    const saved = JSON.parse(privatePrefs.get(DEMO_KEY) ?? "null") as DemoOwn | null;
    if (saved?.shared && saved.public) return saved;
  } catch {
    // A broken entry starts over.
  }
  return {
    shared: { name: demo.me.privateName ?? demo.me.name, note: demo.me.about || null, home_city: demo.me.homeCity ? { name: demo.me.homeCity } : null },
    public: { name: null, city: demo.me.homeCity ?? null, city_point: null, about: null, links: [] },
  };
}
function demoSave(next: DemoOwn) {
  privatePrefs.set(DEMO_KEY, JSON.stringify(next));
  demo.me.about = next.shared.note ?? "";
  if (next.shared.name) demo.me.name = demo.me.privateName = next.shared.name;
  if (next.shared.home_city?.name) demo.me.homeCity = next.shared.home_city.name;
  applyShared(next.shared);
  demo.me.publicAbout = next.public.about ?? undefined;
  demo.me.publicLinks = next.public.links ?? [];
  saveDemo();
}

const demoApi: OwnProfileApi = {
  shared: async () => demoLoad().shared,
  updateShared: (change) => serial(async () => {
    const own = demoLoad();
    own.shared = change(own.shared);
    demoSave(own);
    return own.shared;
  }),
  setPrivateName: (name) => serial(async () => {
    const own = demoLoad();
    own.shared = { ...own.shared, name: name.trim() || null };
    demoSave(own);
  }),
  publicFields: async () => demoLoad().public,
  updatePublic: (change) => serial(async () => {
    const own = demoLoad();
    own.public = { ...own.public, ...change };
    demoSave(own);
    applyPublicProfile(own.public);
    return own.public;
  }),
};

/** The own profile's data source, or null before anything can be saved (no backend support). */
export function ownProfileApi(account: boolean): OwnProfileApi | null {
  if (!REAL_BACKEND) return demoApi;
  const shared = backend().sharedProfile;
  const pub = backend().publicProfile;
  if (!shared) return null;
  return {
    shared: () => shared.get(),
    updateShared: (change) => serial(async () => {
      const next = await shared.set(change(await shared.get()));
      applyShared(next);
      return next;
    }),
    setPrivateName: (name) => serial(async () => { await shared.setName(name); }),
    ...(account && pub ? {
      publicFields: () => pub.get(),
      updatePublic: (change: Partial<PublicProfileFields>) => serial(async () => {
        const saved = await pub.set(change);
        applyPublicProfile(saved);
        return saved;
      }),
    } : {}),
  };
}

/** The public shape of one of your ways to reach you. */
export function publicLinkOf(entry: MessengerEntry): PublicLink {
  const platform: PublicLink["platform"] = (["signal", "telegram", "whatsapp", "instagram", "phone", "email"] as MessengerField[]).includes(entry.field)
    ? entry.field as PublicLink["platform"] : "link";
  return { platform, raw: entry.value, href: entry.href, label: entry.value };
}
/** Is this entry also on the public profile? Matched by link, else by the typed value. */
export function isPublic(entry: MessengerEntry, links: PublicLink[] = ownPublic.links): boolean {
  return links.some((link) => (entry.href && link.href === entry.href) || link.raw === entry.value);
}
