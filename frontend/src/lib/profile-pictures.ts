/**
 * Profile picture likes, replies and history (docs/specs/profile-picture-history.md).
 *
 * `backend().profilePictures` lists the pictures a viewer may see (current first, then past ones
 * newest first), loads their images, likes them, shows the owner who liked them and lets the
 * owner choose who sees each past picture or delete it. The real build asks the shared core
 * (`profile_pictures`, `profile_image` with kind `picture:<id>`); the demo keeps everything in
 * this browser, with generated pictures as demo people's past pictures.
 * Apple: SocialHubKit ProfilePictures.swift and ProfilePictureCarouselViews.swift.
 */
import { useEffect, useState } from "react";
import { backend } from "./backend";
import type { PictureLiker, PictureVisibility, ProfilePicture, ProfilePicturesBackend } from "./backend/types";
import { demo, personById } from "./demo";
import { generatedAvatarSrc } from "./generated-avatar";
import { avatarSrc } from "./media";
import { observable, useStore } from "./store";
import { t } from "./i18n";
import { formatDate, formatNumber } from "./i18n/format";

export type { PictureLiker, PictureVisibility, ProfilePicture } from "./backend/types";

/** "Only me", "People I’ve met", "Everyone" in the UI language. */
export function visibilityLabel(visibility: PictureVisibility): string {
  if (visibility === "owner") return t("pictures.visibilityOwner");
  return visibility === "met" ? t("pictures.visibilityMet") : t("pictures.visibilityEveryone");
}
export const VISIBILITIES: PictureVisibility[] = ["owner", "met", "everyone"];

/** "From March 2026" under a past picture (when it was set). */
export function pictureFrom(picture: Pick<ProfilePicture, "setAt">): string {
  return t("pictures.from", { date: formatDate(picture.setAt, { month: "long", year: "numeric" }) });
}
/** "2 of 5". */
export const pictureCounter = (index: number, count: number) =>
  t("pictures.counter", { index: formatNumber(index + 1), count: formatNumber(count) });
/** "1 like", "3 likes". */
export const likesLabel = (count: number) => t("pictures.likes", { count });
/** "3 likes. Show who liked it" (the owner's count button). */
export const showLikersLabel = (count: number) => t("pictures.showLikers", { count });

/** The pictures of `personId` this viewer may see, loaded once per open viewer. */
export function useProfilePictures(personId: string | undefined, enabled = true) {
  useStore();
  const api = backend().profilePictures;
  const [pictures, setPictures] = useState<ProfilePicture[] | null>(null);
  const [revision, setRevision] = useState(0);
  useEffect(() => {
    if (!api || !personId || !enabled) return;
    let live = true;
    void api.list(personId).then((list) => { if (live) setPictures(list); }, () => { if (live) setPictures([]); });
    return () => { live = false; };
  }, [api, personId, enabled, revision]);
  return { pictures, setPictures, reload: () => setRevision((n) => n + 1) };
}

/** One picture's image (a URL), loaded on demand; past pictures have only their large size. */
export function usePictureImage(personId: string | undefined, picture: ProfilePicture | undefined, size: "small" | "medium" | "large") {
  const [url, setUrl] = useState<string | null>(null);
  useEffect(() => {
    setUrl(null);
    const api = backend().profilePictures;
    if (!api || !personId || !picture) return;
    let live = true;
    void api.image(personId, picture, size).then((u) => { if (live) setUrl(u); }, () => {});
    return () => { live = false; };
  }, [personId, picture?.id, size]);
  return url;
}

// ---- demo (fixtures) ----------------------------------------------------------------------

const DAY = 24 * 3600 * 1000;
interface FixturePast { id: string; setAt: number; retiredAt: number; visibility: PictureVisibility; src: string }
/** Likes in this browser: count and whether you liked it, by picture id. */
const fixture = observable({
  liked: {} as Record<string, boolean>,
  counts: {} as Record<string, number>,
  /** Your own past pictures (the demo starts with one). */
  own: null as FixturePast[] | null,
  /** Demo people's past pictures you deleted… (never: only yours can be deleted). */
});
let fixtureNow = Date.UTC(2026, 11, 1);
/** Tests may pin "now" for stable dates. */
export function setFixturePictureNow(ms: number) {
  fixtureNow = ms;
}

function ownPast(): FixturePast[] {
  fixture.own ??= [{
    id: "me:past-1", setAt: fixtureNow - 420 * DAY, retiredAt: fixtureNow - 60 * DAY, visibility: "owner",
    src: generatedAvatarSrc("me/past-1"),
  }];
  return fixture.own;
}
/** The demo: your picture became a past picture (Only me) after a replacement. */
export function fixturePictureReplaced(previousSrc: string, setAt = fixtureNow - 30 * DAY) {
  if (!previousSrc) return;
  const id = `me:past-${Date.now().toString(36)}${Math.random().toString(36).slice(2, 6)}`;
  fixture.own = [{ id, setAt, retiredAt: Date.now(), visibility: "owner", src: previousSrc }, ...ownPast()];
}

/** Demo people: two past pictures (one for everyone, one for people they met). */
function peoplePast(personId: string): FixturePast[] {
  return [
    { id: `${personId}:past-1`, setAt: fixtureNow - 300 * DAY, retiredAt: fixtureNow - 90 * DAY, visibility: "everyone", src: generatedAvatarSrc(`${personId}/past-1`) },
    { id: `${personId}:past-2`, setAt: fixtureNow - 700 * DAY, retiredAt: fixtureNow - 300 * DAY, visibility: "met", src: generatedAvatarSrc(`${personId}/past-2`) },
  ];
}
function seededCount(id: string) {
  let h = 0;
  for (const c of id) h = (h * 31 + c.charCodeAt(0)) >>> 0;
  return h % 7;
}
function fixtureLikes(id: string, own: boolean) {
  const base = fixture.counts[id] ?? seededCount(id) + (own ? 1 : 0);
  return { likes: base, liked: !!fixture.liked[id] };
}

export const fixtureProfilePictures: ProfilePicturesBackend = {
  async list(personId) {
    const own = personId === "me";
    const person = own ? demo.me : personById(personId);
    const out: ProfilePicture[] = [];
    if (person.avatar || own) {
      const id = `${own ? "me" : person.id}:now`;
      out.push({ id, kind: own ? "private" : "public", current: true, setAt: fixtureNow - 30 * DAY, ai: !!person.avatarAi,
        sizes: 3, ...fixtureLikes(id, own), ...(own ? { visibility: "met" as const } : {}) });
    }
    const past = own ? ownPast() : peoplePast(person.id).filter((p) => p.visibility === "everyone" || person.connected);
    for (const p of past) out.push({
      id: p.id, kind: "public", current: false, setAt: p.setAt, retiredAt: p.retiredAt, ai: false, sizes: 1,
      ...fixtureLikes(p.id, own), ...(own ? { visibility: p.visibility } : {}),
    });
    return out;
  },
  async image(personId, picture) {
    if (picture.current) {
      const person = personId === "me" ? demo.me : personById(personId);
      return person.avatar ? avatarSrc(person) : null;
    }
    const all = personId === "me" ? ownPast() : peoplePast(personId);
    return all.find((p) => p.id === picture.id)?.src ?? null;
  },
  async like(id, liked) {
    const { likes } = fixtureLikes(id, false);
    if (!!fixture.liked[id] === liked) return;
    fixture.liked[id] = liked;
    fixture.counts[id] = Math.max(0, likes + (liked ? 1 : -1));
  },
  async likes(id) {
    const count = fixtureLikes(id, true).likes;
    return demo.people.filter((p) => !p.dummy).slice(0, count).map((p, i): PictureLiker => ({
      personId: p.id, name: p.name, handle: p.handle, at: fixtureNow - (i + 1) * 3600_000,
    }));
  },
  async setVisibility(id, visibility) {
    fixture.own = ownPast().map((p) => (p.id === id ? { ...p, visibility } : p));
  },
  async remove(id) {
    fixture.own = ownPast().filter((p) => p.id !== id);
    delete fixture.counts[id];
    delete fixture.liked[id];
  },
};
