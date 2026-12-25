import { defineConfig, devices } from '@playwright/test';
import { tmpdir } from 'node:os';
import path from 'node:path';

// Real-mode browser tests use the loopback stack started by scripts/e2b/suite.sh.
// Use localhost for the web origin and WebAuthn RP ID.
const ci = !!process.env.CI;
const proof = process.env.SOCIALHUB_EXPORT_PROOF === '1';
export const API_URL = process.env.SOCIALHUB_API_URL ?? 'http://localhost:8017';
/**
 * Chromium's fake camera plays this file. A test writes a QR frame into it just before it
 * opens the scanner (tests/real/backend.ts showToCamera), so the real camera and QR decoder
 * read the code; there is no photo upload in the scanner any more.
 */
export const FAKE_CAMERA = path.join(tmpdir(), 'socialhub-fake-camera.mjpeg');
const camera = { args: ['--use-fake-ui-for-media-stream', '--use-fake-device-for-media-stream', `--use-file-for-fake-video-capture=${FAKE_CAMERA}`] };
export default defineConfig({
  testDir: './tests/real',
  fullyParallel: false,
  workers: 1,
  retries: 0,
  timeout: 90000,
  expect: { timeout: 15000 },
  reporter: ci
    ? [['list'], ['html', { outputFolder: 'test-results/real-report', open: 'never' }], ['json', { outputFile: 'test-results/real-results.json' }]]
    : [['list'], ['html', { outputFolder: 'test-results/real-report', open: 'never' }]],
  outputDir: 'test-results/real',
  use: {
    baseURL: 'http://localhost:5188',
    reducedMotion: 'reduce',
    actionTimeout: 15000,
    trace: 'retain-on-failure',
    video: proof ? 'on' : ci ? 'retain-on-failure' : 'off',
    screenshot: 'only-on-failure',
    permissions: ['geolocation'],
    geolocation: { latitude: 52.5132, longitude: 13.4537, accuracy: 20 },
  },
  projects: [
    // Every flow in Chromium (passkeys need its virtual authenticator).
    { name: 'chromium', use: { ...devices['Desktop Chrome'], launchOptions: camera, permissions: ['geolocation', 'camera', 'microphone'], viewport: { width: 1440, height: 900 }, ...(proof ? { video: { mode: 'on', size: { width: 1440, height: 900 } } } : {}) } },
    { name: 'phone', ...(process.env.SOCIALHUB_PHONE_SIZE === '1' ? {} : { grep: /@phone/ }), use: { ...devices['iPhone 13'], defaultBrowserType: 'chromium', launchOptions: camera, permissions: ['geolocation', 'camera', 'microphone'], viewport: { width: 390, height: 844 }, ...(proof ? { video: { mode: 'on', size: { width: 390, height: 844 } } } : {}) } },
    {
      name: "pwa",
      testMatch: "**/pwa.spec.ts",
      use: {
        ...devices["Pixel 7"], channel: "chromium", viewport: { width: 390, height: 844 },
        ...(proof ? { launchOptions: { slowMo: 180 }, video: { mode: "on", size: { width: 390, height: 844 } } } : {}),
      },
    },
    // The core in a worker with sync XHR, IndexedDB and Web Locks: smoke in the other engines.
    { name: 'firefox', grep: /@engines/, use: { ...devices['Desktop Firefox'], viewport: { width: 1440, height: 900 } } },
    { name: 'webkit', grep: /@engines/, use: { ...devices['Desktop Safari'], viewport: { width: 1440, height: 900 } } },
  ],
  webServer: process.env.SOCIALHUB_EXTERNAL_WEB ? undefined : {
    command: 'pnpm exec vite preview --outDir build-real --host localhost --port 5188 --strictPort',
    url: 'http://localhost:5188/',
    reuseExistingServer: !ci,
    timeout: 60000,
  },
});
