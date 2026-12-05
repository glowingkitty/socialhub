/**
 * Profile image picking (signed-up accounts only): presentation state for the picker in the
 * signup photo steps and in Edit profile. The photo is prepared on this device in three sizes
 * (`prepareProfilePicture`, docs/specs/profile-images.md "Sizes"); the check, the encryption of the private image and the upload are
 * done by the shared core (`backend().profileImages`).
 */
import { useEffect, useRef, useState } from "react";
import { backend } from "./backend";
import type { ProfileImageKind } from "./backend/types";
import { prepareProfilePicture, type ProfilePicture } from "./demo-post-media";

export type { ProfileImageKind } from "./backend/types";

/** What the picker shows. `preview` is an object URL of the chosen picture (large) or the saved one (small). */
export type ProfileImagePickerState =
  | { step: "empty" }
  | { step: "preparing" }
  | { step: "chosen"; preview: string }
  | { step: "checking"; preview: string }
  | { step: "rejected"; preview?: string; reason: ProfileImageRejection }
  | { step: "done"; preview: string; ai?: boolean };

export type ProfileImageRejection =
  | "no_face" | "ai_generated" | "explicit" | "guidelines" | "invalid" | "not_allowed"
  | "unavailable" | "suspended" | "account_required" | "failed";

export const REJECTION_TEXT: Record<ProfileImageRejection, string> = {
  no_face: "We couldn’t clearly see a face. Your private photo should show you, so people you’ve met can recognise you.",
  ai_generated: "AI-generated pictures can’t be your private photo. Please use a real photo of yourself.",
  explicit: "This picture can’t be used: nudity and sexual content aren’t allowed. Swimwear is fine.",
  guidelines: "This picture breaks the community guidelines.",
  invalid: "This picture couldn’t be prepared. Try another one.",
  not_allowed: "This picture can’t be used.",
  unavailable: "Pictures can’t be checked right now. Try again in a few minutes.",
  suspended: "Your account is suspended and will be reviewed.",
  account_required: "Create an account to add profile photos.",
  failed: "This picture couldn’t be saved. Try again.",
};

/**
 * The hint on the own profile for a picture saved before the three sizes (≈480/≈1280 px):
 * nothing is regenerated on the server, so only a new upload makes full screen sharp.
 */
export const LEGACY_PICTURE_TEXT = "Upload your picture again for a sharper full-screen view.";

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
    ["account_suspended", "suspended"],
    ["account_required", "account_required"],
    ["invalid", "invalid"],
  ];
  for (const [code, reason] of known) if (raw.includes(code)) return reason;
  if (/^503\b/.test(raw)) return "unavailable";
  return "failed";
}

/**
 * Picker state for one image kind: choose (prepared on this device, then shown), save (the
 * server check runs once, "Checking your photo…"), remove. Starts from the saved image.
 */
export function useProfileImagePicker(kind: ProfileImageKind) {
  const images = backend().profileImages;
  const saved = images?.current(kind) ?? null;
  const [state, setState] = useState<ProfileImagePickerState>(() =>
    saved ? { step: "done", preview: saved.url, ai: saved.ai } : { step: "empty" });
  const prepared = useRef<ProfilePicture | null>(null);
  const urls = useRef<string[]>([]);
  useEffect(() => () => {
    // Saved previews belong to the backend's cache; only the chosen ones are ours.
    for (const url of urls.current) if (url !== images?.current(kind)?.url) URL.revokeObjectURL(url);
  }, []);

  async function choose(file: File) {
    setState({ step: "preparing" });
    try {
      const photo = await prepareProfilePicture(file);
      prepared.current = photo;
      // The large size: the own-profile sheet shows the chosen picture full screen.
      const preview = URL.createObjectURL(photo.large);
      urls.current.push(preview);
      setState({ step: "chosen", preview });
    } catch {
      prepared.current = null;
      setState({ step: "rejected", reason: "invalid" });
    }
  }
  async function save() {
    const photo = prepared.current;
    if (!images || !photo || (state.step !== "chosen" && state.step !== "rejected") || !("preview" in state) || !state.preview) return;
    const preview = state.preview;
    setState({ step: "checking", preview });
    try {
      const { ai } = await images.set(kind, photo);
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
  /** Back to the saved image (or empty) after a rejection or a chosen photo. */
  function reset() {
    prepared.current = null;
    const current = images?.current(kind);
    setState(current ? { step: "done", preview: current.url, ai: current.ai } : { step: "empty" });
  }
  return { state, choose, save, remove, reset, canRetry: !!prepared.current };
}
