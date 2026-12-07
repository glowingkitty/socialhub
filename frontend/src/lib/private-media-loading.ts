/**
 * Private profile media that exists but isn't on this device yet (docs/specs/profile-images.md
 * "Own devices"): the own private picture or background replaced on another own device, or a
 * connection's newer one whose keys are still on their way. It shows as loading, never as the
 * public picture or background. Code-drawn, neutral, readable in light and dark.
 *
 * Apple counterpart: ProfileAvatar.loading and ProfileBackground.loading (SocialHubKit).
 */
import type { ProfileBackground } from "./profile-backgrounds";
import { CENTER } from "./profile-crop";

/** `Person.avatar` while the private picture loads. */
export const LOADING_AVATAR = "loading:private";
export const isLoadingAvatar = (avatar: string | undefined) => avatar === LOADING_AVATAR;

const svg = (body: string, w: number, h: number) =>
  `data:image/svg+xml;utf8,${encodeURIComponent(
    `<svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}" data-loading="private">${body}</svg>`,
  )}`;

const pulse = '<animate attributeName="fill-opacity" values="0.22;0.4;0.22" dur="1.6s" repeatCount="indefinite"/>';

/** A grey disc that breathes slowly, with a small spinner arc. */
export const loadingAvatarSrc = svg(
  `<rect width="160" height="160" fill="#8a8f98" fill-opacity="0.3">${pulse}</rect>` +
    '<circle cx="80" cy="80" r="22" fill="none" stroke="#ffffff" stroke-opacity="0.85" stroke-width="6" stroke-linecap="round" stroke-dasharray="90 60">' +
    '<animateTransform attributeName="transform" type="rotate" from="0 80 80" to="360 80 80" dur="1s" repeatCount="indefinite"/></circle>',
  160,
  160,
);

const loadingBackgroundSrc = svg(`<rect width="1600" height="1000" fill="#8a8f98" fill-opacity="0.3">${pulse}</rect>`, 1600, 1000);

/** The background shown while the private one loads. */
export function loadingBackground(): ProfileBackground & { loading: true } {
  return { card: loadingBackgroundSrc, header: loadingBackgroundSrc, crop: { header: CENTER, card: CENTER }, loading: true };
}

/** Backoff for asking again while private media is pending: 5 s doubling up to a minute. */
export function pendingRetryMs(attempt: number) {
  return Math.min(60_000, 5_000 * 2 ** Math.max(0, attempt));
}
