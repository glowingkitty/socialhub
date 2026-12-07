/**
 * Profile picture sizes (docs/specs/profile-images.md "Sizes"). Every profile picture, private
 * and public, is prepared on this device in three sizes and each place loads the one it needs:
 * - small ≈160 px: post authors, People and chat list rows, chat headers (avatars up to ~53 CSS
 *   px, so 40 px on a 3× screen is still sharp);
 * - medium ≈1024 px: People grid tiles (up to ~420 CSS px at 2×, iPad/Mac/desktop), the large
 *   circle on a profile page; it was ≈640 px before 7 Dec 2026 (blocky on wide grids), such
 *   pictures are backfilled to 1024 (server for public, the owner's device for private);
 * - large ≈2048 px: the full-screen view when the picture is tapped.
 * Small and medium are sized by the short edge (an avatar shows the centred square), large by
 * the long edge (full screen shows the whole picture). Never upscaled.
 *
 * Pictures saved before 5 Dec 2026 have two sizes (≈480 and ≈1280 px): small is their thumb,
 * medium and large their large one, until they are backfilled silently (no prompt): public ones
 * by the server's worker, the private one by the owner's device in the shared core when it
 * refreshes the own status. Small and medium are derived from the large picture, which stays
 * the large one (never upscaled).
 *
 * Apple counterpart: apple/SocialHubKit/Sources/SocialHubKit/ProfileImages.swift
 * (ProfileImageSize, ProfileImageLimits.pictureSize).
 */
import { observable } from "./store";

export type ProfilePictureSize = "small" | "medium" | "large";

export const PROFILE_PICTURE_EDGES: Record<ProfilePictureSize, number> = { small: 160, medium: 1024, large: 2048 };
/** Byte ceilings per size (JPEG quality steps down until it fits; the server takes ≤ 4 MiB). */
export const PROFILE_PICTURE_MAX_BYTES: Record<ProfilePictureSize, number> = { small: 256 * 1024, medium: 1024 * 1024, large: 3_500_000 };
/** A very wide or tall picture keeps its small and medium sizes within this many times the edge. */
const LONG_EDGE_FACTOR = 4;

/** Pixel size of `size` for an oriented `width`×`height` picture. */
export function profilePictureSize(width: number, height: number, size: ProfilePictureSize) {
  const edge = PROFILE_PICTURE_EDGES[size];
  const long = Math.max(width, height);
  const short = Math.min(width, height);
  const scale = size === "large"
    ? Math.min(1, edge / long)
    : Math.min(1, edge / short, (edge * LONG_EDGE_FACTOR) / long);
  return { width: Math.max(1, Math.round(width * scale)), height: Math.max(1, Math.round(height * scale)) };
}

/**
 * The size an avatar drawn `cssPixels` wide needs on a screen with `pixelRatio` (retina aware):
 * up to 160 device pixels small, up to 1024 medium, else large.
 */
export function avatarSizeFor(cssPixels: number, pixelRatio = typeof window === "undefined" ? 1 : window.devicePixelRatio || 1): ProfilePictureSize {
  const pixels = cssPixels * pixelRatio;
  return pixels <= PROFILE_PICTURE_EDGES.small ? "small" : pixels <= PROFILE_PICTURE_EDGES.medium ? "medium" : "large";
}


/**
 * How many sizes the own pictures on this device have (0: none, 2: saved before the three
 * sizes and not yet backfilled, 3), kept by the real backend from `profile_image_status`.
 */
export const ownPictureSizes = observable<Record<"private" | "public", number>>({ private: 0, public: 0 });
