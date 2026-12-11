/**
 * The Whistle model (crates/socialhub-whistle, frontend/scripts/fetch-whistle-model.mjs), served
 * from SocialHub's own origin. Apache-2.0, Cactus Compute, Inc.
 */
export const MODEL_BYTES = 16_919_407;
export const MODEL_SHA256 = "b6e02f048568ac5d01a2042556c658061e699acbc0aa2a1439f52f3d461dffeb";
/** Cache API bucket; a new model version gets a new name and the old one is dropped. */
export const MODEL_CACHE = "socialhub-whistle-v1";
/** "17 MB" in the one-time download note. */
export const MODEL_MB = Math.round(MODEL_BYTES / 1e6);
