import { existsSync, readFileSync } from 'node:fs';

/**
 * Media mode of the server under test (src/lib/media.ts). The whole suite runs in both modes:
 * `VITE_SOCIALHUB_MEDIA=none pnpm exec playwright test` starts the dev server in media-off mode
 * (playwright.config.ts passes the variable through). Once scripts/prepare-public.sh has removed
 * the demo media table, media-off is the only mode.
 */
export const DEMO_MEDIA_SHIPPED = existsSync(new URL('../src/lib/demo-media-files.ts', import.meta.url));
export const MEDIA_OFF = process.env.VITE_SOCIALHUB_MEDIA === 'none' || !DEMO_MEDIA_SHIPPED;

/**
 * URL path prefixes that must never be requested in media-off mode, derived from the removal
 * manifest (docs/reports/media-remove.txt): `frontend/static/<dir>/**` -> `/<dir>/`.
 */
export function removedMediaPrefixes(): string[] {
  const manifest = readFileSync(new URL('../../docs/reports/media-remove.txt', import.meta.url), 'utf8');
  const prefixes = new Set<string>();
  for (const line of manifest.split('\n')) {
    const match = line.trim().match(/^frontend\/static\/([^/*]+)\//);
    if (match) prefixes.add(`/${match[1]}/`);
  }
  return [...prefixes];
}
