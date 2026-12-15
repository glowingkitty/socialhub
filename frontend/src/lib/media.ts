/**
 * Demo media mode and the code-drawn placeholders that replace demo photos, videos and stickers.
 *
 * Spec (keep in sync with docs/specs/media-placeholders.md; the Apple app draws the same output):
 *
 * MODE
 * - "full": demo media files from frontend/static/{images,media,stickers} (listed only in
 *   ./demo-media-files.ts). "none": removable demo media is replaced with placeholders.
 * - Order: query `?media=none|full` (remembered for the tab in sessionStorage "socialhub-media",
 *   so same-tab iframes follow it) > build/dev env `VITE_SOCIALHUB_MEDIA=none` > "full".
 *   Without ./demo-media-files.ts (deleted by scripts/prepare-public.sh --apply) it is always "none".
 * - Only network/static URLs are replaced; `data:` and `blob:` URLs (the user's own photos,
 *   code-drawn contact avatars) are shown unchanged in both modes.
 *
 * HASH: FNV-1a 32-bit over the UTF-8 bytes of the key: h = 0x811C9DC5; for each byte b:
 *   h = (h XOR b) * 0x01000193 mod 2^32. Keys: avatar = person id (e.g. "marco", "me");
 *   cover = "cover/" + person id; post picture or video = "post/" + post id;
 *   event = "event/" + id; space = "space/" + id; project = "project/" + id;
 *   composer example = "compose/" + example name; sticker = "sticker/" + sticker id ("hello/hi").
 *
 * PALETTE (index: hex): 0 #AE5136, 1 #167B80, 2 #D27B32, 3 #6B5CA5, 4 #3F7D4E, 5 #2F5D8A,
 *   6 #B4476E, 7 #8A6A3B. Fixed for light and dark appearance.
 *
 * AVATAR (160 x 160): linear gradient at 135° (top-left -> bottom-right corner) from
 *   PALETTE[h % 8] to PALETTE[(h >>> 8) % 8]; if both indices are equal the second becomes
 *   (index + 1) % 8. Initials in white (#FFFFFF), weight 600, size 64, centred.
 *   Initials: split the trimmed name on whitespace; take the first two words; of each take the
 *   first letter or digit (Unicode \p{L} or \p{N}; words without one are skipped); uppercase.
 *   A single-word name gives one letter. No letter at all gives "?".
 *
 * PICTURE (viewBox = intrinsic size; landscape 600 x 400, portrait 300 x 400, square 400 x 400;
 *   shown with aspect-fill like the photo it replaces): background PALETTE[h % 8]; pattern
 *   (h >>> 16) % 4 drawn in #FFFFFF at opacity 0.22, spacing S = 40:
 *   0 dots: circles r = 6 at (20 + 40i, 20 + 40j) for all i, j with centre inside the frame.
 *   1 diagonal lines: stroke 8, lines from (40k, 0) to (40k - H, H) for k = 0 .. ceil((W + H) / 40).
 *   2 concentric circles: stroke 8, no fill, centre (W/2, H/2), r = 40k for k = 1 .. ceil(hypot(W, H) / 80).
 *   3 grid: stroke 3, vertical lines x = 20 + 40i (x < W), horizontal lines y = 20 + 40j (y < H).
 *   No text.
 * VIDEO: the PICTURE for the post plus a play glyph at the centre (cx, cy), with
 *   s = 0.14 * min(W, H): circle r = s, #000000 at opacity 0.35; white triangle
 *   (cx - 0.35s, cy - 0.5s), (cx - 0.35s, cy + 0.5s), (cx + 0.55s, cy). No video is loaded.
 * STICKER (160 x 160): rounded square x = y = 8, size 144, corner radius 32, fill PALETTE[h % 8];
 *   glyph (h >>> 16) % 4 in #FFFFFF at opacity 0.9: 0 circle r 36 at (80, 80);
 *   1 triangle (80, 42) (118, 110) (42, 110); 2 diamond (80, 40) (120, 80) (80, 120) (40, 80);
 *   3 ring r 34, stroke 14, no fill, at (80, 80).
 */

import { generatedAvatarSrc, hasIdentityKey } from "./generated-avatar";
import { isLoadingAvatar, loadingAvatarSrc } from "./private-media-loading";

export type MediaMode = "full" | "none";
export type PictureShape = "landscape" | "portrait" | "square";

// The demo media table is optional: Vite resolves the glob at build time and yields {} once
// scripts/prepare-public.sh has deleted the file. Under plain Node (unit specs importing
// fixtures) `import.meta.env` is undefined and the table is empty too.
type MediaTable = Record<string, string>;
const tableModules: Record<string, MediaTable> = import.meta.env
  ? import.meta.glob<MediaTable>("./demo-media-files.ts", { eager: true, import: "DEMO_MEDIA_FILES" })
  : {};
const DEMO_FILES: MediaTable = Object.values(tableModules)[0] ?? {};
export const DEMO_MEDIA_AVAILABLE = Object.keys(DEMO_FILES).length > 0;

const STORAGE_KEY = "socialhub-media";
function preferredMode(): MediaMode {
  let chosen: string | null = null;
  try {
    if (typeof location !== "undefined") {
      chosen = new URLSearchParams(location.search).get("media");
      if (chosen === "none" || chosen === "full") sessionStorage.setItem(STORAGE_KEY, chosen);
      else chosen = sessionStorage.getItem(STORAGE_KEY);
    }
  } catch {
    // Storage blocked: the query parameter still applies to this page load.
  }
  if (chosen === "none" || chosen === "full") return chosen;
  return import.meta.env?.VITE_SOCIALHUB_MEDIA === "none" ? "none" : "full";
}

const configuredMediaMode = preferredMode();
// Catalog photos are declared by the API. Their availability is independent of demo assets.
export const catalogPhotosOff = configuredMediaMode === "none";
export const MEDIA_MODE: MediaMode = DEMO_MEDIA_AVAILABLE ? configuredMediaMode : "none";
export const mediaOff = MEDIA_MODE === "none";
if (typeof document !== "undefined") document.documentElement.dataset.media = MEDIA_MODE;

/** Demo media references used by fixtures: the file URL, or a `media:` key once the files are gone. */
const demoFile = (key: string) => DEMO_FILES[key] ?? `media:${key}`;
export const demoPhoto = (name: string) => demoFile(`photo/${name}`);
export const demoVideo = (name: string) => demoFile(`video/${name}`);
export const demoSticker = (id: string) => demoFile(`sticker/${id}`);
/** The recorded UI walkthrough gallery (it shows the demo photos), when it is still shipped. */
export const PROOF_GALLERY: string | undefined = DEMO_FILES["page/proof-gallery"];

export const PLACEHOLDER_PALETTE = ["#AE5136", "#167B80", "#D27B32", "#6B5CA5", "#3F7D4E", "#2F5D8A", "#B4476E", "#8A6A3B"] as const;
const SIZES: Record<PictureShape, [number, number]> = { landscape: [600, 400], portrait: [300, 400], square: [400, 400] };
const FG = 'fill="#FFFFFF" fill-opacity="0.22"';
const FG_STROKE = (width: number) => `fill="none" stroke="#FFFFFF" stroke-opacity="0.22" stroke-width="${width}"`;

/** FNV-1a 32-bit over the UTF-8 bytes of `key`. */
export function fnv1a(key: string): number {
  let hash = 0x811c9dc5;
  for (const byte of new TextEncoder().encode(key)) hash = Math.imul(hash ^ byte, 0x01000193) >>> 0;
  return hash >>> 0;
}

export function placeholderInitials(name: string): string {
  const letters = name
    .trim()
    .split(/\s+/)
    .slice(0, 2)
    .map((word) => word.match(/[\p{L}\p{N}]/u)?.[0] ?? "")
    .filter(Boolean);
  return letters.length ? letters.join("").toUpperCase() : "?";
}

export function avatarColors(id: string): [string, string] {
  const hash = fnv1a(id);
  const first = hash % 8;
  let second = (hash >>> 8) % 8;
  if (second === first) second = (second + 1) % 8;
  return [PLACEHOLDER_PALETTE[first], PLACEHOLDER_PALETTE[second]];
}

const escapeXml = (text: string) => text.replace(/[<>&"']/g, (char) => `&#${char.charCodeAt(0)};`);
const svgData = (svg: string) => `data:image/svg+xml;charset=utf-8,${encodeURIComponent(svg)}`;
const cache = new Map<string, string>();
const cached = (key: string, draw: () => string) => {
  let value = cache.get(key);
  if (!value) cache.set(key, (value = svgData(draw())));
  return value;
};

export function avatarPlaceholder(id: string, name: string): string {
  return cached(`avatar\u0000${id}\u0000${name}`, () => {
    const [from, to] = avatarColors(id);
    return `<svg xmlns="http://www.w3.org/2000/svg" width="160" height="160" viewBox="0 0 160 160" data-placeholder="avatar"><defs><linearGradient id="g" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="${from}"/><stop offset="1" stop-color="${to}"/></linearGradient></defs><rect width="160" height="160" fill="url(#g)"/><text x="80" y="80" dy="0.35em" text-anchor="middle" font-family="Lexend Deca, Inter, system-ui, sans-serif" font-size="64" font-weight="600" fill="#FFFFFF">${escapeXml(placeholderInitials(name))}</text></svg>`;
  });
}

function pattern(index: number, width: number, height: number): string {
  const parts: string[] = [];
  if (index === 0) {
    for (let x = 20; x < width; x += 40) for (let y = 20; y < height; y += 40) parts.push(`<circle cx="${x}" cy="${y}" r="6"/>`);
    return `<g ${FG}>${parts.join("")}</g>`;
  }
  if (index === 1) {
    for (let k = 0; k <= Math.ceil((width + height) / 40); k++) parts.push(`<line x1="${40 * k}" y1="0" x2="${40 * k - height}" y2="${height}"/>`);
    return `<g ${FG_STROKE(8)}>${parts.join("")}</g>`;
  }
  if (index === 2) {
    const count = Math.ceil(Math.hypot(width, height) / 80);
    for (let k = 1; k <= count; k++) parts.push(`<circle cx="${width / 2}" cy="${height / 2}" r="${40 * k}"/>`);
    return `<g ${FG_STROKE(8)}>${parts.join("")}</g>`;
  }
  for (let x = 20; x < width; x += 40) parts.push(`<line x1="${x}" y1="0" x2="${x}" y2="${height}"/>`);
  for (let y = 20; y < height; y += 40) parts.push(`<line x1="0" y1="${y}" x2="${width}" y2="${y}"/>`);
  return `<g ${FG_STROKE(3)}>${parts.join("")}</g>`;
}

function pictureSvg(key: string, shape: PictureShape, video: boolean): string {
  const [width, height] = SIZES[shape];
  const hash = fnv1a(key);
  let glyph = "";
  if (video) {
    const cx = width / 2, cy = height / 2, s = 0.14 * Math.min(width, height);
    const point = (x: number, y: number) => `${+x.toFixed(2)},${+y.toFixed(2)}`;
    glyph = `<circle cx="${cx}" cy="${cy}" r="${+s.toFixed(2)}" fill="#000000" fill-opacity="0.35"/><polygon points="${point(cx - 0.35 * s, cy - 0.5 * s)} ${point(cx - 0.35 * s, cy + 0.5 * s)} ${point(cx + 0.55 * s, cy)}" fill="#FFFFFF"/>`;
  }
  return `<svg xmlns="http://www.w3.org/2000/svg" width="${width}" height="${height}" viewBox="0 0 ${width} ${height}" preserveAspectRatio="xMidYMid slice" data-placeholder="${video ? "video" : "image"}"><rect width="${width}" height="${height}" fill="${PLACEHOLDER_PALETTE[hash % 8]}"/>${pattern((hash >>> 16) % 4, width, height)}${glyph}</svg>`;
}

export const picturePlaceholder = (key: string, shape: PictureShape = "landscape") =>
  cached(`picture\u0000${key}\u0000${shape}`, () => pictureSvg(key, shape, false));
export const videoPlaceholder = (key: string, shape: PictureShape = "portrait") =>
  cached(`video\u0000${key}\u0000${shape}`, () => pictureSvg(key, shape, true));

export function stickerPlaceholder(id: string): string {
  return cached(`sticker\u0000${id}`, () => {
    const hash = fnv1a(`sticker/${id}`);
    const glyph = [
      '<circle cx="80" cy="80" r="36" fill="#FFFFFF" fill-opacity="0.9"/>',
      '<polygon points="80,42 118,110 42,110" fill="#FFFFFF" fill-opacity="0.9"/>',
      '<polygon points="80,40 120,80 80,120 40,80" fill="#FFFFFF" fill-opacity="0.9"/>',
      '<circle cx="80" cy="80" r="34" fill="none" stroke="#FFFFFF" stroke-opacity="0.9" stroke-width="14"/>',
    ][(hash >>> 16) % 4];
    return `<svg xmlns="http://www.w3.org/2000/svg" width="160" height="160" viewBox="0 0 160 160" data-placeholder="sticker"><rect x="8" y="8" width="144" height="144" rx="32" fill="${PLACEHOLDER_PALETTE[hash % 8]}"/>${glyph}</svg>`;
  });
}

// ---- Resolvers used by components: the real URL in "full" mode, a placeholder in "none". ----

/** True for URLs that stay as they are in both modes (the user's own photos, code-drawn images). */
const isLocal = (url: string) => url.startsWith("data:") || url.startsWith("blob:");
const replaced = (url: string | undefined) => !!url && (mediaOff || url.startsWith("media:")) && !isLocal(url);

/**
 * A person's shown picture: their photo (its placeholder in "none" mode), else the generated
 * avatar of their identity (lib/generated-avatar.ts, docs/specs/generated-avatars.md). "" only
 * for your own profile while this device has no identity yet (the person glyph).
 */
export function avatarSrc(person: { id: string; name: string; avatar: string }): string {
  if (isLoadingAvatar(person.avatar)) return loadingAvatarSrc;
  if (!person.avatar) return person.id === "me" && !hasIdentityKey("me") ? "" : generatedAvatarSrc(person.id);
  return replaced(person.avatar) ? avatarPlaceholder(person.id, person.name) : person.avatar;
}
export function coverSrc(person: { id: string; cover: string }): string {
  return replaced(person.cover) ? picturePlaceholder(`cover/${person.id}`, "landscape") : person.cover;
}
/** A post, event, space, project or composer picture. `key` is "<kind>/<id>". */
export function pictureSrc(key: string, url: string, shape: PictureShape = "landscape"): string {
  return replaced(url) ? picturePlaceholder(key, shape) : url;
}
/** Whether a video should be shown as its placeholder instead of a <video> element. */
export const videoOff = (url: string | undefined) => replaced(url);
export function stickerSrc(sticker: { id: string; src: string }): string {
  return replaced(sticker.src) ? stickerPlaceholder(sticker.id) : sticker.src;
}
