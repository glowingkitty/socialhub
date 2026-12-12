import type { InkStroke } from "./drawing";
/**
 * Profile image picking (signed-up accounts only): presentation state for the picker in the
 * signup photo steps, Edit profile and the own picture sheet. The photo is cropped to a square on
 * this device (`ProfileCropEditor`, docs/specs/profile-images.md "Crop before upload") and only
 * the crop is prepared in three sizes (`prepareProfilePictureCrop`, "Sizes"); the check, the
 * encryption of the private image and the upload are done by the shared core
 * (`backend().profileImages`).
 */
import { useStore } from "#lib/store";
import { useEffect, useRef, useState } from "react";
import { backend } from "./backend";
import type { ProfileImageKind } from "./backend/types";
import { mediaProvenance, type AiProvenance } from "./backend/media-provenance";
import { openCropSource, prepareProfilePictureCrop, type CropSource, type ProfilePicture } from "./demo-post-media";
import { CENTER, cleanCrop, cropAroundFace, type CropPoint } from "./profile-crop";
import { t, type MessageKey, type MessageParams } from "./i18n";

export type { ProfileImageKind } from "./backend/types";

/**
 * What the picker shows. `preview`: while cropping, the local preview of the picture being
 * cropped (`point` is the crop on it); after it, the prepared large size; when saved, the small one.
 */
export type ProfileImagePickerState =
  | { step: "empty" }
  | { step: "preparing" }
  | { step: "cropping"; preview: string; point: CropPoint; fresh: boolean }
  | { step: "checking"; preview: string }
  | { step: "rejected"; preview?: string; reason: ProfileImageRejection }
  | { step: "done"; preview: string; ai?: boolean };

export type ProfileImageRejection =
  | "no_face" | "ai_generated" | "explicit" | "guidelines" | "invalid" | "not_allowed"
  | "unavailable" | "paused" | "suspended" | "account_required" | "failed";

/** A message key without placeholders. */
type PlainKey = { [K in MessageKey]: MessageParams[K] extends undefined ? K : never }[MessageKey];

/** A record whose values are the messages of `keys`, translated when read (never at import). */
export function translatedRecord<K extends string>(keys: Record<K, PlainKey>): Record<K, string> {
  const record = {} as Record<K, string>;
  for (const key of Object.keys(keys) as K[]) Object.defineProperty(record, key, { get: () => t(keys[key]), enumerable: true });
  return record;
}

export const REJECTION_KEYS: Record<ProfileImageRejection, PlainKey> = {
  no_face: "profile.rejectNoFace",
  // The private picture must be a real photo (the server refuses AI-generated ones): no "Try again",
  // the same picture would fail again; only "Choose another" and "Cancel".
  ai_generated: "profile.rejectAiGenerated",
  explicit: "profile.rejectExplicit",
  guidelines: "profile.rejectGuidelines",
  invalid: "profile.rejectInvalid",
  not_allowed: "profile.rejectNotAllowed",
  unavailable: "profile.rejectUnavailable",
  paused: "profile.rejectPaused",
  suspended: "profile.rejectSuspended",
  account_required: "profile.rejectAccountRequired",
  failed: "profile.rejectFailed",
};
export const REJECTION_TEXT = translatedRecord(REJECTION_KEYS);

/** Core error ("422: image_no_face", …) → the reason shown under the picker. */
export function profileImageRejection(error: unknown): ProfileImageRejection {
  const raw = error instanceof Error ? error.message : String(error);
  const known: [string, ProfileImageRejection][] = [
    ["image_no_face", "no_face"],
    ["image_ai_generated", "ai_generated"],
    ["image_explicit", "explicit"],
    ["image_guidelines", "guidelines"],
    ["image_variants_mismatch", "invalid"],
    ["image_not_allowed", "not_allowed"],
    ["image_check_unavailable", "unavailable"],
    // A provider needs the owner (used-up plan, refused key): no "try again" (server alerts).
    ["image_check_paused", "paused"],
    ["account_suspended", "suspended"],
    ["account_required", "account_required"],
    ["invalid", "invalid"],
  ];
  for (const [code, reason] of known) if (raw.includes(code)) return reason;
  if (/^503\b/.test(raw)) return "unavailable";
  return "failed";
}

/**
 * Picker state for one image kind: choose (opened on this device, then cropped to a square),
 * save (only the crop is prepared; the server check runs once, "Checking your photo…"),
 * reposition (the saved large size cropped again), remove. Starts from the saved image.
 */
export function useProfileImagePicker(kind: ProfileImageKind) {
  useStore();
  const images = backend().profileImages;
  const saved = images?.current(kind) ?? null;
  const [editing, setState] = useState<ProfileImagePickerState>();
  // The account can restore its pictures after the viewer has already opened.
  const state: ProfileImagePickerState = editing ??
    (saved ? { step: "done", preview: saved.url, ai: saved.ai } : { step: "empty" });
  /** The picture being cropped (stays on this device). */
  const source = useRef<CropSource | null>(null);
  /** Reposition: the same picture in a new crop (no past picture; likes kept). */
  const samePicture = useRef(false);
  /** The prepared crop, kept for "Try again". */
  const prepared = useRef<ProfilePicture | null>(null);
  const provenance = useRef<AiProvenance | undefined>(undefined);
  const urls = useRef<string[]>([]);
  const openVersion = useRef(0);
  useEffect(() => () => {
    ++openVersion.current;
    source.current?.dispose();
    // Saved previews belong to the backend's cache; only the prepared ones are ours.
    for (const url of urls.current) if (url !== images?.current(kind)?.url) URL.revokeObjectURL(url);
  }, []);

  function dropSource() {
    source.current?.dispose();
    source.current = null;
  }
  async function open(blob: Blob, fresh: boolean, check: boolean) {
    const version = ++openVersion.current;
    setState({ step: "preparing" });
    try {
      dropSource();
      prepared.current = null;
      const reading = fresh && kind === "public" ? mediaProvenance(blob) : undefined;
      const picture = await openCropSource(blob, { check });
      const declaration = await reading;
      if (version !== openVersion.current) { picture.dispose(); return; }
      source.current = picture;
      provenance.current = declaration;
      samePicture.current = !fresh;
      const face = fresh ? await import("./private-photo/check")
        .then(({ locateProfileFace }) => locateProfileFace(blob)).catch(() => undefined) : undefined;
      if (version !== openVersion.current) return;
      const point = face ? cropAroundFace(picture.width, picture.height, face) : CENTER;
      setState({ step: "cropping", preview: picture.preview, point, fresh });
    } catch {
      if (version !== openVersion.current) return;
      dropSource();
      setState({ step: "rejected", reason: "invalid" });
    }
  }
  async function choose(file: File) {
    await open(file, true, true);
  }
  /** Crop the saved picture again: its large size (an older, uncropped one: from its centred square). */
  async function reposition() {
    const current = images?.current(kind);
    if (!images || !current || state.step !== "done") return;
    try {
      const large = (await images.sized("me", current.url, "large")) ?? current.url;
      await open(await (await fetch(large)).blob(), false, false);
    } catch {
      setState({ step: "rejected", reason: "invalid" });
    }
  }
  /** Prepare the square crop (only those pixels) and check and save it; without a crop, try the prepared one again. */
  async function save(point?: CropPoint, strokes?: InkStroke[]) {
    if (!images) return;
    if (state.step === "cropping") {
      if (!source.current) return;
      const at = cleanCrop(point ?? state.point);
      setState({ step: "checking", preview: state.preview });
      try {
        const declaration = provenance.current;
        prepared.current = await prepareProfilePictureCrop(source.current, at, kind === "public" ? strokes : undefined);
        prepared.current.aiProvenance = declaration;
      } catch {
        setState({ step: "rejected", reason: "invalid" });
        return;
      }
      dropSource();
      const large = URL.createObjectURL(prepared.current.large);
      urls.current.push(large);
      return upload(prepared.current, large);
    }
    if (state.step === "rejected" && prepared.current && state.preview) return upload(prepared.current, state.preview);
  }
  async function upload(photo: ProfilePicture, preview: string) {
    if (!images) return;
    setState({ step: "checking", preview });
    try {
      const { ai } = await images.set(kind, photo, { samePicture: samePicture.current });
      prepared.current = null;
      setState(images.current(kind) ? undefined : { step: "done", preview, ai });
    } catch (error) {
      setState({ step: "rejected", preview, reason: profileImageRejection(error) });
    }
  }
  async function remove() {
    if (!images) return;
    const before = state;
    setState({ step: "preparing" });
    try {
      await images.remove(kind);
      prepared.current = null;
      setState(undefined);
    } catch (error) {
      setState(before.step === "done" ? before : { step: "rejected", reason: profileImageRejection(error) });
    }
  }
  /** Back to the saved image (or empty) after a rejection or a cancelled crop. */
  function reset() {
    ++openVersion.current;
    prepared.current = null;
    dropSource();
    setState(undefined);
  }
  return { state, choose, reposition, save, remove, reset, canRetry: !!prepared.current };
}
