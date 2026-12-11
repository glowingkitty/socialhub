import type { InkStroke } from "./drawing";
/**
 * Profile image picking (signed-up accounts only): presentation state for the picker in the
 * signup photo steps, Edit profile and the own picture sheet. The photo is cropped to a square on
 * this device (`ProfileCropEditor`, docs/specs/profile-images.md "Crop before upload") and only
 * the crop is prepared in three sizes (`prepareProfilePictureCrop`, "Sizes"); the check, the
 * encryption of the private image and the upload are done by the shared core
 * (`backend().profileImages`).
 */
import { useEffect, useRef, useState } from "react";
import { backend } from "./backend";
import type { ProfileImageKind } from "./backend/types";
import { openCropSource, prepareProfilePictureCrop, type CropSource, type ProfilePicture } from "./demo-post-media";
import { CENTER, cleanCrop, cropAroundFace, type CropPoint } from "./profile-crop";
import { pictureReplaced } from "./verification/state";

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

export const REJECTION_TEXT: Record<ProfileImageRejection, string> = {
  no_face: "We couldn’t clearly see a face. Your private photo should show you, so people you’ve met can recognise you.",
  // The private picture must be a real photo (the server refuses AI-generated ones): no "Try again",
  // the same picture would fail again; only "Choose another" and "Cancel".
  ai_generated: "AI-generated images aren’t allowed as your private profile picture, because people you’ve met need to recognise you.",
  explicit: "This picture can’t be used: nudity and sexual content aren’t allowed. Swimwear is fine.",
  guidelines: "This picture breaks the community guidelines.",
  invalid: "This picture couldn’t be prepared. Try another one.",
  not_allowed: "This picture can’t be used.",
  unavailable: "Pictures can’t be checked right now. Try again in a few minutes.",
  paused: "Photo checks are paused on our side, so this picture wasn’t saved. We’ve been alerted and are fixing it; you don’t need to keep trying.",
  suspended: "Your account is suspended and will be reviewed.",
  account_required: "Create an account to add profile photos.",
  failed: "This picture couldn’t be saved. Try again.",
};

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
  const images = backend().profileImages;
  const saved = images?.current(kind) ?? null;
  const [state, setState] = useState<ProfileImagePickerState>(() =>
    saved ? { step: "done", preview: saved.url, ai: saved.ai } : { step: "empty" });
  /** The picture being cropped (stays on this device). */
  const source = useRef<CropSource | null>(null);
  /** The prepared crop, kept for "Try again". */
  const prepared = useRef<ProfilePicture | null>(null);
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
      const picture = await openCropSource(blob, { check });
      if (version !== openVersion.current) { picture.dispose(); return; }
      source.current = picture;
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
        prepared.current = await prepareProfilePictureCrop(source.current, at, kind === "public" ? strokes : undefined);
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
      const { ai, verification } = await images.set(kind, photo);
      // A verified person's badge was removed (not clearly the same person): the card returns.
      if (kind === "private") pictureReplaced(verification ?? "none");
      prepared.current = null;
      setState({ step: "done", preview: images.current(kind)?.url ?? preview, ai });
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
      setState({ step: "empty" });
    } catch (error) {
      setState(before.step === "done" ? before : { step: "rejected", reason: profileImageRejection(error) });
    }
  }
  /** Back to the saved image (or empty) after a rejection or a cancelled crop. */
  function reset() {
    ++openVersion.current;
    prepared.current = null;
    dropSource();
    const current = images?.current(kind);
    setState(current ? { step: "done", preview: current.url, ai: current.ai } : { step: "empty" });
  }
  return { state, choose, reposition, save, remove, reset, canRetry: !!prepared.current };
}
