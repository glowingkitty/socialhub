/**
 * The face picture of someone without an account ("Introduce yourself", owner, 1 Jan 2027). It is
 * cropped around the face and checked on this device, then kept in the end-to-end encrypted private
 * profile (docs/specs/private-profile.md `photo`) and travels in the sealed introduction
 * (docs/specs/invite-links.md). Nothing of it reaches the server readable, and no check asks it.
 */
import { openCropSource, prepareProfilePictureCrop } from "./demo-post-media";
import { profileImageRejection, type ProfileImageRejection } from "./profile-images";
import { CENTER, cropAroundFace } from "./profile-crop";

/** The private profile's own limit for a picture, decoded. */
export const GUEST_PICTURE_MAX_BYTES = 48 * 1024;
const EDGES = [512, 400, 320, 240];

/** The square as a JPEG that fits into the sealed introduction. */
async function fit(square: Blob): Promise<Blob> {
  const image = await createImageBitmap(square);
  try {
    for (const edge of EDGES) for (const quality of [0.85, 0.7, 0.55]) {
      const canvas = document.createElement("canvas");
      canvas.width = canvas.height = Math.min(edge, image.width);
      canvas.getContext("2d")!.drawImage(image, 0, 0, canvas.width, canvas.height);
      const blob = await new Promise<Blob | null>((resolve) => canvas.toBlob(resolve, "image/jpeg", quality));
      if (blob && blob.size <= GUEST_PICTURE_MAX_BYTES) return blob;
    }
  } finally {
    image.close();
  }
  throw new Error("invalid");
}

/** The chosen picture, ready to be shared sealed, or why not. */
export async function prepareGuestPicture(file: File): Promise<{ picture: Blob } | { reason: ProfileImageRejection }> {
  let source;
  try {
    source = await openCropSource(file);
  } catch {
    return { reason: "invalid" };
  }
  try {
    const { checkPrivatePhoto, locateProfileFace } = await import("./private-photo/check");
    const face = await locateProfileFace(file).catch(() => undefined);
    const crop = await prepareProfilePictureCrop(source, face ? cropAroundFace(source.width, source.height, face) : CENTER);
    await checkPrivatePhoto(crop.large);
    return { picture: await fit(crop.medium) };
  } catch (error) {
    return { reason: profileImageRejection(error) };
  } finally {
    source.dispose();
  }
}
