/**
 * In-app notifications: banners that slide in from the top for connection requests, accepted
 * connections and new chat messages. Presentation state only; what to announce is decided
 * by the caller (`social.ts`). The Apple app mirrors this in `InAppBanner.swift`.
 */
import { observable } from "./store";

export type BannerKind = "request" | "message-request" | "accepted" | "message" | "moderation";
export interface Banner {
  id: string;
  kind: BannerKind;
  title: string;
  body?: string;
  avatar?: string;
  /** Where tapping the banner leads. */
  href?: string;
  onOpen?: () => void;
}

/** At most this many banners show at once; older ones leave first. */
export const MAX_BANNERS = 3;
/** Visible time before a banner leaves by itself (paused while hovered, touched or focused). */
export const BANNER_MS = 5000;

export const banners = observable({ list: [] as Banner[] });

let next = 1;
export function pushBanner(banner: Omit<Banner, "id"> & { id?: string }) {
  const id = banner.id ?? `banner-${next++}`;
  if (banners.list.some((entry) => entry.id === id)) return id;
  banners.list = [...banners.list, { ...banner, id }].slice(-MAX_BANNERS);
  return id;
}
export function dismissBanner(id: string) {
  banners.list = banners.list.filter((entry) => entry.id !== id);
}
export function clearBanners() {
  banners.list = [];
}
