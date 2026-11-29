/** Limits for post attachments, in one place for the composer, the media pipeline and messages. */
export const MAX_POST_IMAGES = 8;
/** Photos as chosen (before they are scaled down on this device). */
export const MAX_POST_FILE_BYTES = 40 * 1024 * 1024;
/** Longest video a post can carry. */
export const MAX_POST_VIDEO_SECONDS = 3 * 60;
/** Videos as chosen: they are transcoded on this device, so the source may be large. */
export const MAX_POST_VIDEO_SOURCE_BYTES = 4 * 1024 * 1024 * 1024;
/** Photo variants (long edge in px); never upscaled. */
export const PHOTO_THUMB_EDGE = 480;
export const PHOTO_FEED_EDGE = 1280;
export const PHOTO_FULL_EDGE = 2560;
export const PHOTO_QUALITY = 0.82;
/** Upload limits of the small variants (core contract). */
export const THUMB_MAX_BYTES = 1024 * 1024;
export const FEED_MAX_BYTES = 2 * 1024 * 1024;

/** Characters per post (owner decision, 29 Nov 2026: Instagram's caption limit); the server enforces it too. */
export const POST_TEXT_LIMIT = 2200;
/** The composer shows its character counter from here. */
export const POST_TEXT_COUNTER_FROM = 2000;
