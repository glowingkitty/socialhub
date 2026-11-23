import { defineConfig, devices } from '@playwright/test';

// End-to-end tests of the hidden real-backend test build (VITE_BACKEND_MODE=real) against a
// running SocialHub server. CI only (.github/workflows/web-core.yml): Postgres, Dragonfly and
// Garage S3 as service containers, the server and CLI built from this commit.
//
// The test build is served on `localhost` (not 127.0.0.1) so WebAuthn's RP ID `localhost`
// matches; the server's origin/CORS settings point at it.
const ci = !!process.env.CI;
export const API_URL = process.env.SOCIALHUB_API_URL ?? 'http://localhost:8017';
export default defineConfig({
  testDir: './tests/real',
  fullyParallel: false,
  workers: 1,
  retries: 0,
  timeout: 90000,
  expect: { timeout: 15000 },
  reporter: ci
    ? [['list'], ['github'], ['html', { outputFolder: 'test-results/real-report', open: 'never' }], ['json', { outputFile: 'test-results/real-results.json' }]]
    : [['list'], ['html', { outputFolder: 'test-results/real-report', open: 'never' }]],
  outputDir: 'test-results/real',
  use: {
    baseURL: 'http://localhost:5188',
    reducedMotion: 'reduce',
    trace: 'retain-on-failure',
    video: ci ? 'retain-on-failure' : 'off',
    screenshot: 'only-on-failure',
    permissions: ['geolocation'],
    geolocation: { latitude: 52.5132, longitude: 13.4537, accuracy: 20 },
  },
  projects: [
    // Every flow in Chromium (passkeys need its virtual authenticator).
    { name: 'chromium', use: { ...devices['Desktop Chrome'], viewport: { width: 1440, height: 900 } } },
    // The core in a worker with sync XHR, IndexedDB and Web Locks: smoke in the other engines.
    { name: 'firefox', grep: /@engines/, use: { ...devices['Desktop Firefox'], viewport: { width: 1440, height: 900 } } },
    { name: 'webkit', grep: /@engines/, use: { ...devices['Desktop Safari'], viewport: { width: 1440, height: 900 } } },
  ],
  webServer: {
    command: 'pnpm exec vite preview --outDir build-real --host localhost --port 5188 --strictPort',
    url: 'http://localhost:5188/',
    reuseExistingServer: !ci,
    timeout: 60000,
  },
});
