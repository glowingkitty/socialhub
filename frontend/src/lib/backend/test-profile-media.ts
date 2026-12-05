/**
 * Test builds only (`VITE_SOCIALHUB_TEST`): fixture specs can stand in for the real backend's
 * profile pictures and backgrounds by setting `window.__socialhubProfileMedia = true` before the
 * app loads (tests/flows/profile-crop.spec.ts). The own profile then opens the same picture and
 * background sheets as a signed-up account, and every "upload" is kept in
 * `window.__socialhubProfileUploads` (the exact blobs the device would send), so a spec can check
 * that only the cropped sizes leave the device. Never set in a normal build.
 */
import { demo } from "../demo";
import type { BackgroundKind, ProfileBackground } from "../profile-backgrounds";
import type { ProfileBackgroundsBackend, ProfileImageKind, ProfileImagesBackend } from "./types";

type Upload =
  | { what: "picture"; kind: ProfileImageKind; small: Blob; medium: Blob; large: Blob }
  | { what: "background"; kind: BackgroundKind; card: Blob; header: Blob };
type TestWindow = { __socialhubProfileMedia?: boolean; __socialhubProfileUploads?: Upload[] };

export function testProfileMediaEnabled(): boolean {
  if (!import.meta.env?.VITE_SOCIALHUB_TEST) return false;
  return !!(globalThis as TestWindow).__socialhubProfileMedia;
}

function record(upload: Upload) {
  const w = globalThis as TestWindow;
  (w.__socialhubProfileUploads ??= []).push(upload);
}

const pictures: Record<ProfileImageKind, { url: string; ai: boolean; sizes: number; medium: string; large: string } | null> = { private: null, public: null };
const backgrounds: Record<BackgroundKind, ProfileBackground | null> = { private: null, public: null };

function applyPictures() {
  const shown = pictures.private ?? pictures.public;
  demo.me.avatar = shown?.url ?? "";
  demo.me.publicAvatar = pictures.public?.url ?? "";
}
function applyBackgrounds() {
  demo.me.background = backgrounds.private ?? backgrounds.public ?? null;
  demo.me.publicBackground = backgrounds.public;
}

export const testProfileImages: ProfileImagesBackend = {
  available: () => testProfileMediaEnabled(),
  current: (kind) => pictures[kind],
  async set(kind, { small, medium, large }) {
    record({ what: "picture", kind, small, medium, large });
    pictures[kind] = { url: URL.createObjectURL(small), medium: URL.createObjectURL(medium), large: URL.createObjectURL(large), ai: false, sizes: 3 };
    applyPictures();
    return { ai: false };
  },
  async remove(kind) {
    pictures[kind] = null;
    applyPictures();
  },
  async sized(person, shown, size) {
    if (person !== "me") return null;
    const own = Object.values(pictures).find((p) => p?.url === shown);
    return own ? own[size] : null;
  },
};

export const testProfileBackgrounds: ProfileBackgroundsBackend = {
  available: () => testProfileMediaEnabled(),
  current: (kind) => backgrounds[kind],
  async set(kind, { card, header }, crop) {
    record({ what: "background", kind, card, header });
    backgrounds[kind] = { card: URL.createObjectURL(card), header: URL.createObjectURL(header), crop };
    applyBackgrounds();
    return { ai: false };
  },
  async remove(kind) {
    backgrounds[kind] = null;
    applyBackgrounds();
  },
};
