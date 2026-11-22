import { defineConfig } from '@playwright/test';

// Full suites run in GitHub Actions only (.github/workflows/frontend.yml, 4 shards).
// On the dev server run at most one narrowly targeted spec while debugging.
const ci = !!process.env.CI;
// Frame-sampling motion specs. CI runs them in their own serial job (PW_MOTION=only) and
// excludes them from the parallel shards (PW_MOTION=skip). Unset locally: no filter.
const MOTION_SPECS = [
  '**/flows/motion.spec.ts',
  '**/flows/posts-motion.spec.ts',
  '**/flows/floating-controls.spec.ts',
  '**/components/shell-motion.spec.ts',
  '**/components/button-effects.spec.ts',
];
const motion = process.env.PW_MOTION;
// Every context starts with reduced motion emulated, and the dev server is started with the
// VITE_SOCIALHUB_TEST flag, which finishes CSS transitions/animations immediately under reduced
// motion (src/lib/test-motion.css). Motion specs opt back in with
// test.use({ reducedMotion: 'no-preference' }) or page.emulateMedia(...).
export default defineConfig({
  testDir: './tests',
  ...(motion === 'only' ? { testMatch: MOTION_SPECS } : motion === 'skip' ? { testIgnore: MOTION_SPECS } : {}),
  fullyParallel: ci,
  workers: Number(process.env.PW_WORKERS) || (ci ? 2 : 1),
  retries: ci ? 1 : 0,
  timeout: 30000,
  expect: { timeout: 8000 },
  reporter: ci
    ? [['list'], ['github'], ['blob', { outputDir: 'test-results/blob' }]]
    : [['list'], ['html', { outputFolder: 'test-results/report', open: 'never' }]],
  outputDir: 'test-results/browser',
  use: {
    baseURL: 'http://127.0.0.1:5187',
    reducedMotion: 'reduce',
    trace: ci ? 'on-first-retry' : 'retain-on-failure',
    video: ci ? 'off' : 'retain-on-failure',
    screenshot: 'only-on-failure',
  },
  projects: [
    { name: 'phone', use: { viewport: { width: 390, height: 844 } } },
    { name: 'laptop', use: { viewport: { width: 1440, height: 900 } } },
  ],
  webServer: {
    command: 'pnpm dev',
    env: { VITE_SOCIALHUB_TEST: '1' },
    url: 'http://127.0.0.1:5187/people',
    reuseExistingServer: !ci,
    timeout: 90000,
  },
});
