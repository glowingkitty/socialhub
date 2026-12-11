import type { InkStroke } from "./drawing";
/**
 * Profile backgrounds (docs/specs/profile-images.md "Backgrounds"): presentation state for the
 * background pickers (signup step, Edit profile, the own-profile background sheet). The picture
 * is cropped on this device to the header's shape (`ProfileCropEditor`), and only the crop is
 * prepared (`prepareProfileBackgroundCrop`: EXIF and location stripped, card and header sizes);
 * the check, the encryption of the private one and the upload are done by the shared core
 * (`backend().profileBackgrounds`). Reposition crops the saved picture again and uploads that.
 */
import { useEffect, useRef, useState, type CSSProperties } from "react";
import { backend } from "./backend";
import { coverSrc } from "./media";
import { openCropSource, prepareProfileBackgroundCrop, type CropSource } from "./demo-post-media";
import { CENTER, cleanCrop, type CropPoint } from "./profile-crop";
import { profileImageRejection, type ProfileImageRejection } from "./profile-images";
import { photoUrl } from "./photo-store";
import type { Person, SavedContact } from "./types";

export type BackgroundKind = "private" | "public";
export { CENTER, cleanCrop, MAX_ZOOM, type CropPoint } from "./profile-crop";
/**
 * The stored visible areas. Backgrounds saved since 5 Dec 2026 are the header crop already and
 * keep both centred; older ones were stored whole and still render with their crops.
 */
export type BackgroundCrop = { header: CropPoint; card: CropPoint };
export type BackgroundShape = keyof BackgroundCrop;
/** A background as shown: object URLs (or fixture paths) of both sizes, crops and the AI label. */
export interface ProfileBackground { card: string; header: string; crop: BackgroundCrop; ai?: boolean; /** The private one is still on its way (lib/private-media-loading.ts). */ loading?: boolean }

export const DEFAULT_CROP: BackgroundCrop = { header: CENTER, card: CENTER };

/** Wire format (canonical JSON has no floats): focus in permille, zoom in percent. */
export type WireCrop = Record<BackgroundShape, { x: number; y: number; zoom: number }>;
export function cropToWire(c: BackgroundCrop): WireCrop {
  const one = (p: CropPoint) => { const q = cleanCrop(p); return { x: Math.round(q.x * 1000), y: Math.round(q.y * 1000), zoom: Math.round(q.zoom * 100) }; };
  return { header: one(c.header), card: one(c.card) };
}
export function cropFromWire(w: WireCrop | null | undefined): BackgroundCrop {
  if (!w?.header || !w.card) return DEFAULT_CROP;
  const one = (p: { x: number; y: number; zoom: number }) => cleanCrop({ x: p.x / 1000, y: p.y / 1000, zoom: p.zoom / 100 });
  return { header: one(w.header), card: one(w.card) };
}

/**
 * CSS for an `<img>` filling its box: "cover", with the focus point at the same relative place
 * in the box (object-position) and the zoom around it. The Apple app uses the same formula
 * (`BackgroundCrop.frame` in SocialHubKit), so both show the same area at any size.
 */
export function cropStyle(c: CropPoint): CSSProperties {
  const at = `${(c.x * 100).toFixed(2)}% ${(c.y * 100).toFixed(2)}%`;
  return { objectFit: "cover", objectPosition: at, transformOrigin: at, transform: c.zoom > 1 ? `scale(${c.zoom})` : undefined };
}

/**
 * The background a viewer sees: real accounts carry `background` (the private one for
 * connections, else the public one; decided where it is loaded), demo people their fixture cover
 * centred. `null`: the default style (the accent shape, the card's surface).
 */
export function backgroundOf(person: Person | undefined): ProfileBackground | null {
  if (!person) return null;
  if (person.background !== undefined) return person.background;
  if (!person.cover || (person.id.startsWith("contact:") && person.cover === person.avatar)) return null;
  const src = coverSrc(person);
  return src ? { card: src, header: src, crop: DEFAULT_CROP } : null;
}

/** One display source for a profile, its People cards and contact lists. */
export function displayProfileBackground(person?: Person, contact?: SavedContact): ProfileBackground & { generated?: boolean } | null {
  const id = contact ? `contact:${contact.id}` : person?.id;
  const stored = contact ? photoUrl(contact.backgroundId) : undefined;
  if (stored) return { card: stored, header: stored, crop: DEFAULT_CROP };
  if (!contact) {
    const background = backgroundOf(person);
    if (background) return background;
  }
  if (!id) return null;
  const generated = generatedProfileBackground(id);
  return { card: generated, header: generated, crop: DEFAULT_CROP, generated: true };
}

/** Same seeded HSV ellipses as the native profile background. */
export function generatedProfileBackground(id: string): string {
  let seed = 2166136261;
  for (const byte of new TextEncoder().encode(id)) seed = Math.imul(seed ^ byte, 16777619) >>> 0;
  function next(range: number) {
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
    return (seed >>> 8) % range;
  }
  function hsv(hue: number, saturation: number, value: number) {
    const channel = (offset: number) => {
      const k = (offset + hue / 60) % 6;
      return Math.round(255 * value * (1 - saturation * Math.max(0, Math.min(k, 4 - k, 1))));
    };
    return `rgb(${channel(5)},${channel(3)},${channel(1)})`;
  }
  const hue = next(360);
  const shapes = Array.from({ length: 4 }, (_, layer) => {
    const x = next(105) - 25;
    const y = next(105) - 25;
    const width = next(48) + 35;
    const height = next(54) + 29;
    const fill = hsv((hue + next(105)) % 360, 0.34 + layer * 0.08, 0.94 - layer * 0.09);
    return `<ellipse cx="${x + width / 2}" cy="${y + height / 2}" rx="${width / 2}" ry="${height / 2}" fill="${fill}" opacity=".78"/>`;
  }).join("");
  const svg = `<svg xmlns="http://www.w3.org/2000/svg" width="640" height="640" viewBox="0 0 100 100" preserveAspectRatio="none"><path d="M0 0h100v100H0z" fill="${hsv(hue, 0.30, 0.82)}"/>${shapes}</svg>`;
  return `data:image/svg+xml,${encodeURIComponent(svg)}`;
}

export type BackgroundRejection = ProfileImageRejection;
export const BACKGROUND_REJECTION_TEXT: Record<BackgroundRejection, string> = {
  no_face: "This picture can’t be used.",
  ai_generated: "This picture can’t be used.",
  explicit: "This picture can’t be used: nudity and sexual content aren’t allowed. Swimwear is fine.",
  guidelines: "This picture breaks the community guidelines.",
  invalid: "This picture couldn’t be prepared. Try another one.",
  not_allowed: "This picture can’t be used.",
  unavailable: "Pictures can’t be checked right now. Try again in a few minutes.",
  paused: "Photo checks are paused on our side, so this picture wasn’t saved. We’ve been alerted and are fixing it; you don’t need to keep trying.",
  suspended: "Your account is suspended and will be reviewed.",
  account_required: "Create an account to add a background.",
  failed: "This picture couldn’t be saved. Try again.",
};

/**
 * What a background picker shows. `preview` is the header size (object URL); while cropping it is
 * the local preview of the picture being cropped, `point` the header crop on it.
 */
export type BackgroundPickerState =
  | { step: "empty" }
  | { step: "preparing" }
  | { step: "cropping"; preview: string; point: CropPoint; fresh: boolean }
  | { step: "checking"; preview: string; point: CropPoint }
  | { step: "rejected"; preview?: string; point?: CropPoint; reason: BackgroundRejection }
  | { step: "done"; preview: string; card: string; crop: BackgroundCrop; ai?: boolean };

/**
 * Picker state for one background: choose (opened here, then cropped to the header's shape),
 * save (only the crop is prepared and checked once, "Checking your picture…"), reposition (the
 * saved picture cropped again from its current crop, then checked and saved like a new one) and
 * remove.
 */
export function useBackgroundPicker(kind: BackgroundKind) {
  const api = backend().profileBackgrounds;
  const saved = api?.current(kind) ?? null;
  const fromSaved = (b: ProfileBackground | null): BackgroundPickerState =>
    b ? { step: "done", preview: b.header, card: b.card, crop: b.crop, ai: b.ai } : { step: "empty" };
  const [state, setState] = useState<BackgroundPickerState>(() => fromSaved(saved));
  /** The picture being cropped (stays on this device). */
  const source = useRef<CropSource | null>(null);
  /** The prepared crop, kept for "Try again". */
  const prepared = useRef<{ card: Blob; header: Blob } | null>(null);
  // Follow the saved background when another place (sheet, Edit profile) changes it.
  const savedKey = saved ? `${saved.header}|${JSON.stringify(saved.crop)}` : "";
  useEffect(() => {
    setState((s) => (s.step === "done" || s.step === "empty" ? fromSaved(api?.current(kind) ?? null) : s));
  }, [savedKey]);
  useEffect(() => () => dropSource(), []);

  function dropSource() {
    source.current?.dispose();
    source.current = null;
  }
  async function open(blob: Blob, point: CropPoint, fresh: boolean, check: boolean) {
    setState({ step: "preparing" });
    try {
      dropSource();
      prepared.current = null;
      source.current = await openCropSource(blob, { check });
      setState({ step: "cropping", preview: source.current.preview, point: cleanCrop(point), fresh });
    } catch {
      dropSource();
      setState({ step: "rejected", reason: "invalid" });
    }
  }
  async function choose(file: File) {
    await open(file, CENTER, true, true);
  }
  /** Crop the saved background again, starting from its current crop (older ones: on the whole picture). */
  async function reposition() {
    if (state.step !== "done") return;
    const { preview, crop } = state;
    try {
      const blob = await (await fetch(preview)).blob();
      await open(blob, crop.header, false, false);
    } catch {
      setState({ step: "rejected", reason: "invalid" });
    }
  }
  /** Prepare the crop (only those pixels), then check and save it. Without a crop: try the prepared one again. */
  async function save(point?: CropPoint, strokes?: InkStroke[]) {
    if (!api) return;
    let picture = prepared.current;
    let preview = "preview" in state ? state.preview : undefined;
    const at = point ?? ("point" in state ? state.point : undefined) ?? CENTER;
    if (state.step === "cropping") {
      if (!source.current) return;
      setState({ step: "checking", preview: state.preview, point: at });
      try {
        picture = await prepareProfileBackgroundCrop(source.current, at, strokes);
      } catch {
        setState({ step: "rejected", preview: state.preview, point: at, reason: "invalid" });
        return;
      }
      prepared.current = picture;
    } else if (state.step !== "rejected" || !picture) return;
    if (!picture || !preview) return;
    setState({ step: "checking", preview, point: at });
    try {
      const r = await api.set(kind, picture, DEFAULT_CROP);
      prepared.current = null;
      dropSource();
      const now = api.current(kind);
      setState(now ? { ...fromSaved(now), ai: r.ai } as BackgroundPickerState : { step: "empty" });
    } catch (error) {
      setState({ step: "rejected", preview, point: at, reason: profileImageRejection(error) });
    }
  }
  async function remove() {
    if (!api) return;
    const before = state;
    setState({ step: "preparing" });
    try {
      await api.remove(kind);
      prepared.current = null;
      dropSource();
      setState({ step: "empty" });
    } catch (error) {
      setState(before.step === "done" ? before : { step: "rejected", reason: profileImageRejection(error) });
    }
  }
  /** Back to the saved background (or empty) after a rejection or a cancelled crop. */
  function reset() {
    prepared.current = null;
    dropSource();
    setState(fromSaved(api?.current(kind) ?? null));
  }
  const canRetry = state.step === "rejected" && !!prepared.current && (state.reason === "unavailable" || state.reason === "failed");
  return { state, choose, reposition, save, remove, reset, canRetry };
}
