import { writeFile } from 'node:fs/promises';
import type { TestInfo } from '@playwright/test';

export function proofCaptions(info: TestInfo) {
  const started = performance.now();
  const cues: string[] = [];
  let last = 0;
  const timestamp = (ms: number) => new Date(ms).toISOString().slice(11, 23);
  return {
    endStep(text: string) {
      const now = Math.floor(performance.now() - started);
      if (now > last) cues.push(`${timestamp(last)} --> ${timestamp(now)}\n${text}`);
      last = now;
    },
    async save() {
      if (process.env.SOCIALHUB_EXPORT_PROOF !== '1' || !cues.length) return;
      await writeFile(info.outputPath('video.vtt'), `WEBVTT\n\n${cues.join('\n\n')}\n`);
    },
  };
}
