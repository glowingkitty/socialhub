/**
 * Composer photo edits feed the normal post pipeline: the edit is drawn on this device
 * (photo-edit-canvas.ts) from the ORIGINAL photo, and the result is prepared exactly like a newly
 * attached photo (`preparePostMedia`: three sizes, metadata dropped, the photo's own output type
 * and quality). The prepared copy gets a new id, so its upload and its AI check start afresh.
 * The original stays in memory until the post is sent, so Reset and re-editing never stack edits.
 */
import { postPhotoType, preparePostMedia, type PreparedPostMedia } from "./demo-post-media";
import { exportEdit } from "./photo-edit-canvas";
import type { PhotoEdit } from "./photo-edit";

/** What an attachment started from, kept until the post is sent. */
export interface DraftOriginal {
  /** The file as it was attached (before any edit). */
  source: Blob;
  /** The settings that made the current attachment from `source` (`null`: unedited). */
  edit: PhotoEdit | null;
  /**
   * Whether `source` really is the attached file. A draft restored after a reload only has its
   * prepared copy: editing starts from that, and there is nothing older to reset to.
   */
  kept: boolean;
}

function photoType(source: Blob): "image/jpeg" | "image/webp" {
  if (source instanceof File) return postPhotoType(source);
  return source.type === "image/jpeg" ? "image/jpeg" : "image/webp";
}

/** The attachment `edit` makes from `original` (`null`: the original again), ready to upload. */
export async function preparePhotoEdit(original: DraftOriginal, edit: PhotoEdit | null, current: PreparedPostMedia): Promise<PreparedPostMedia> {
  const type = photoType(original.source);
  const file = edit
    ? await exportEdit(original.source, edit, { width: current.width, height: current.height })
    : original.source instanceof File ? original.source : new File([original.source], "photo", { type: original.source.type });
  return { ...await preparePostMedia(file, { photoType: type }), aiProvenance: current.aiProvenance };
}

export const sameEdit = (a: PhotoEdit | null, b: PhotoEdit | null) => JSON.stringify(a) === JSON.stringify(b);
