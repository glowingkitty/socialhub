import { writeFile } from 'node:fs/promises';
import type { TestInfo } from '@playwright/test';

/**
 * WebVTT captions for a proof recording. `clip` names the recording they belong to (`video` is
 * the test page's own; a second browser records its own clip). `begin()` marks where the
 * user-facing footage starts (after sign-up and credential setup): cues count from there, and
 * `<clip>.start` holds that offset in ms so the clip is trimmed before it is shared.
 */
export function proofCaptions(info: TestInfo, clip = 'video') {
  const origin = performance.now();
  let started = origin;
  const cues: string[] = [];
  let last = 0;
  const timestamp = (ms: number) => new Date(ms).toISOString().slice(11, 23);
  return {
    begin() {
      started = performance.now();
      cues.length = 0;
      last = 0;
    },
    endStep(text: string) {
      const now = Math.floor(performance.now() - started);
      if (now > last) cues.push(`${timestamp(last)} --> ${timestamp(now)}\n${text}`);
      last = now;
    },
    async save() {
      if (process.env.SOCIALHUB_EXPORT_PROOF !== '1' || !cues.length) return;
      await writeFile(info.outputPath(`${clip}.vtt`), `WEBVTT\n\n${cues.join('\n\n')}\n`);
      if (started > origin) await writeFile(info.outputPath(`${clip}.start`), `${Math.floor(started - origin)}\n`);
    },
  };
}
