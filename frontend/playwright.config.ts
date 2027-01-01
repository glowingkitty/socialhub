import { defineConfig, devices } from '@playwright/test';
import { readdirSync, readFileSync } from 'node:fs';
import { join } from 'node:path';

// Full suites run only in E2B (scripts/e2b.sh playwright|motion|frontend); GitHub Actions is disabled.
// On the dev server run at most one narrowly targeted spec while debugging.
const ci = !!process.env.CI;
// Tests that measure real motion are tagged `{ tag: '@motion' }` and import `test` from
// tests/motion.ts, which turns motion back on for them. CI runs them in their own serial job
// (PW_MOTION=only) and leaves them out of the parallel shards (PW_MOTION=skip). Unset: no filter.
const motion = process.env.PW_MOTION;
const deployed = process.env.PW_BASE_URL;
// Every context starts with reduced motion emulated, and the dev server is started with the
// VITE_SOCIALHUB_TEST flag, which finishes CSS transitions/animations immediately under reduced
// motion (src/lib/test-motion.css). Tests tagged @motion get full motion back (tests/motion.ts);
// others may still switch with page.emulateMedia(...).
// Node-run unit specs import UI modules that call t(): give them the English messages (Vite's
// import.meta.glob, which loads them in the app, doesn't exist here).
const englishDir = join(import.meta.dirname ?? __dirname, 'src/lib/i18n/messages/en');
(globalThis as { __SOCIALHUB_I18N_EN__?: unknown }).__SOCIALHUB_I18N_EN__ = Object.fromEntries(
  readdirSync(englishDir).filter((f) => f.endsWith('.json')).map((f) => [f.slice(0, -5), JSON.parse(readFileSync(join(englishDir, f), 'utf8'))]),
);

export default defineConfig({
  testDir: './tests',
  // tests/real runs against a server with the real-backend build (playwright.real.config.ts).
  testIgnore: ['real/**'],
  ...(motion === 'only' ? { grep: /@motion/ } : motion === 'skip' ? { grepInvert: /@motion/ } : {}),
  fullyParallel: ci,
  workers: Number(process.env.PW_WORKERS) || (ci ? 2 : 1),
  retries: ci ? 1 : 0,
  timeout: 30000,
  expect: { timeout: 8000 },
  reporter: ci
    ? [['list'], ['github'], ['blob', { outputDir: 'test-results/blob' }]]
    : [['list'], ['html', { outputFolder: 'test-results/report', open: 'never' }]],
  outputDir: 'test-results/browser',
  globalSetup: './tests/warm-up.ts',
  use: {
    baseURL: deployed || 'http://127.0.0.1:5187',
    reducedMotion: 'reduce',
    // Specs read English UI text; locale specs set their own (tests/flows/i18n.spec.ts).
    locale: 'en-US',
    trace: ci ? 'on-first-retry' : 'retain-on-failure',
    video: ci ? 'off' : 'retain-on-failure',
    screenshot: 'only-on-failure',
  },
  projects: [
    { name: 'phone', use: { viewport: { width: 390, height: 844 } } },
    { name: 'laptop', use: { viewport: { width: 1440, height: 900 } } },
    // iOS Safari target: WebKit with iPhone emulation, for the specs that cover iPhone-specific media.
    { name: 'iphone-webkit', testMatch: /iphone-.*\.spec\.ts/, use: { ...devices['iPhone 15'] } },
  ],
  webServer: deployed ? undefined : {
    command: process.env.SH_CHAT_BENCH_BUILD ? 'pnpm preview' : 'pnpm dev',
    // VITE_SOCIALHUB_MEDIA=none runs the suite in media-off mode (src/lib/media.ts, tests/media.ts).
    // Specs were written for the earlier design; VITE_SOCIALHUB_DESIGN=refined runs them in the one users get.
    env: { VITE_SOCIALHUB_TEST: '1', VITE_SOCIALHUB_DESIGN: process.env.VITE_SOCIALHUB_DESIGN ?? 'current', VITE_SOCIALHUB_MEDIA: process.env.VITE_SOCIALHUB_MEDIA ?? '', VITE_SOCIALHUB_GUEST_PLUS: process.env.VITE_SOCIALHUB_GUEST_PLUS ?? '' },
    url: 'http://127.0.0.1:5187/people',
    reuseExistingServer: !ci,
    timeout: 90000,
  },
});
