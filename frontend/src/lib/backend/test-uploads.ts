/**
 * Test builds only (`VITE_SOCIALHUB_TEST`): specs can stand in for the real backend's background
 * uploads in the demo composer by setting `window.__socialhubComposerUploads` to a `MediaUploads`
 * (see tests/components/composer-photo-edit.spec.ts). This shows what the composer would upload
 * and which attachments it asks to AI-check. Never set in a normal build.
 */
import type { MediaUploads } from "./types";

export function testMediaUploads(): MediaUploads | undefined {
  if (!import.meta.env?.VITE_SOCIALHUB_TEST) return undefined;
  return (globalThis as { __socialhubComposerUploads?: MediaUploads }).__socialhubComposerUploads;
}
