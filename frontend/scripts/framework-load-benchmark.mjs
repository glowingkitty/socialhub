import { chromium } from '@playwright/test';
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { createServer } from 'node:http';
import { createSecureServer } from 'node:http2';
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { brotliCompressSync, constants } from 'node:zlib';

// Run capture-framework-builds.mjs first. Exact deployed artifacts, identical hosting.
const root = fileURLToPath(new URL('../', import.meta.url));
const output = path.join(root, 'test-results/framework-benchmark');
const captured = JSON.parse(await readFile(path.join(output, 'builds.json'), 'utf8'));
const repeats = Number(process.env.BENCH_REPEATS || 7);
const labels = (process.env.BENCH_LABELS || 'svelte,react-current').split(',');
const runLabel = process.env.BENCH_RUN || 'comparison';
const http2 = process.env.BENCH_HTTP2 === '1';
let certificates;
let tls;
if (http2) {
  certificates = await mkdtemp(path.join(tmpdir(), 'socialhub-bench-tls-'));
  execFileSync('openssl', ['req', '-x509', '-newkey', 'rsa:2048', '-nodes', '-keyout', path.join(certificates, 'key.pem'), '-out', path.join(certificates, 'cert.pem'), '-days', '1', '-subj', '/CN=localhost'], { stdio: 'ignore' });
  tls = { key: await readFile(path.join(certificates, 'key.pem')), cert: await readFile(path.join(certificates, 'cert.pem')), allowHTTP1: true };
}
const profiles = [
  { name: 'phone-4g', viewport: { width: 390, height: 844 }, cpu: 4,
    network: { offline: false, latency: 150, downloadThroughput: 1_600_000 / 8, uploadThroughput: 750_000 / 8, connectionType: 'cellular4g' } },
  { name: 'laptop', viewport: { width: 1440, height: 900 }, cpu: 1 },
].filter(profile => !process.env.BENCH_PROFILE || profile.name === process.env.BENCH_PROFILE);
const mime = { '.js': 'text/javascript', '.css': 'text/css', '.html': 'text/html', '.json': 'application/json', '.svg': 'image/svg+xml', '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg', '.png': 'image/png', '.woff2': 'font/woff2', '.webp': 'image/webp', '.mp4': 'video/mp4' };
const servers = [];
const builds = [];
for (const build of captured.builds.filter(build => labels.includes(build.label))) {
  const directory = path.join(root, build.directory);
  const cache = new Map();
  for (const file of build.files) {
    const bytes = await readFile(path.join(directory, file.path));
    if (createHash('sha1').update(bytes).digest('hex') !== file.uid) throw Error('Snapshot changed: ' + file.path);
    const compressed = /\.(js|css|html|svg|json)$/.test(file.path)
      ? brotliCompressSync(bytes, { params: { [constants.BROTLI_PARAM_QUALITY]: 5 } }) : null;
    cache.set('/' + file.path, { bytes, compressed, etag: `"${file.uid}"`, type: mime[path.extname(file.path)] || 'application/octet-stream' });
  }
  const handler = (req, res) => {
    const url = new URL(req.url, 'http://localhost');
    const file = cache.get(url.pathname === '/' ? '/index.html' : decodeURIComponent(url.pathname));
    if (!file) { res.writeHead(404).end(); return; }
    res.setHeader('Content-Type', file.type);
    res.setHeader('Cache-Control', url.pathname === '/' ? 'public,max-age=0,must-revalidate' : 'public,max-age=31536000,immutable');
    res.setHeader('ETag', file.etag);
    if (req.headers['if-none-match'] === file.etag) { res.writeHead(304).end(); return; }
    const compressed = file.compressed && req.headers['accept-encoding']?.includes('br');
    const body = compressed ? file.compressed : file.bytes;
    if (compressed) res.setHeader('Content-Encoding', 'br');
    res.setHeader('Content-Length', body.length);
    res.end(body);
  };
  const server = http2 ? createSecureServer(tls, handler) : createServer(handler);
  await new Promise(resolve => server.listen(0, '127.0.0.1', resolve));
  servers.push(server);
  builds.push({ ...build, base: process.env.BENCH_LIVE === '1' && build.label === 'react-current'
    ? captured.currentAlias : `${http2 ? 'https' : 'http'}://127.0.0.1:${server.address().port}` });
}

const samples = [];
const browser = await chromium.launch();
const observer = () => {
  sessionStorage.setItem('socialhub-circle-order-v1', 'framework-comparison-2026-10-25');
  // Same fixture population and presentation preference; no user data inserted.
  localStorage.setItem('socialhub-demo-settings-v1', JSON.stringify({ nearbyPeople: 72, profileCards: 'background' }));
  window.__loadBench = { lcp: [], longtasks: [], readyAt: null, firstCardsImagesReadyAt: null };
  new PerformanceObserver(list => window.__loadBench.lcp.push(...list.getEntries().map(entry => ({ startTime: entry.startTime, size: entry.size, element: entry.element?.tagName, url: entry.url })))).observe({ type: 'largest-contentful-paint', buffered: true });
  new PerformanceObserver(list => window.__loadBench.longtasks.push(...list.getEntries().map(entry => ({ startTime: entry.startTime, duration: entry.duration })))).observe({ type: 'longtask', buffered: true });
  function check() {
    const card = document.querySelector('.people-grid .profile-card');
    const nav = document.querySelector('nav[aria-label="Main navigation"]');
    if (card && nav && card.getBoundingClientRect().width > 0) {
      requestAnimationFrame(() => { window.__loadBench.readyAt = performance.now(); });
    } else requestAnimationFrame(check);
  }
  requestAnimationFrame(check);
  function checkImages() {
    const cards = [...document.querySelectorAll('.people-grid .profile-card')].slice(0, 6);
    const images = cards.flatMap(card => [...card.querySelectorAll('img')]);
    if (cards.length === 6 && images.length && images.every(image => image.complete && image.naturalWidth > 0)) {
      window.__loadBench.firstCardsImagesReadyAt = performance.now();
    } else requestAnimationFrame(checkImages);
  }
  requestAnimationFrame(checkImages);
};
async function measure(build, profile, iteration, context, page, cdp, cacheState) {
  const errors = [], failures = [];
  const errorListener = error => errors.push(error.message);
  const failureListener = request => failures.push({ path: new URL(request.url()).pathname, error: request.failure()?.errorText });
  const responseListener = response => { if (response.status() >= 400) failures.push({ path: new URL(response.url()).pathname, status: response.status() }); };
  page.on('pageerror', errorListener); page.on('requestfailed', failureListener);
  page.on('response', responseListener);
  await page.goto(`${build.base}/?palette=orchid&theme=light&benchvisit=${cacheState}#people`, { waitUntil: 'load', timeout: 60000 });
  await page.waitForFunction(() => window.__loadBench?.readyAt !== null, undefined, { timeout: 30000 });
  await page.waitForFunction(() => window.__loadBench?.firstCardsImagesReadyAt !== null, undefined, { timeout: 30000 });
  await page.waitForLoadState('networkidle', { timeout: 30000 });
  await page.evaluate(() => document.fonts.ready);
  await page.waitForTimeout(300);
  const data = await page.evaluate(() => ({
    readyAt: window.__loadBench.readyAt,
    firstCardsImagesReadyAt: window.__loadBench.firstCardsImagesReadyAt,
    fcp: performance.getEntriesByName('first-contentful-paint')[0]?.startTime ?? null,
    lcp: window.__loadBench.lcp.at(-1) ?? null,
    longtasks: window.__loadBench.longtasks,
    navigation: performance.getEntriesByType('navigation')[0].toJSON(),
    resources: performance.getEntriesByType('resource').map(entry => entry.toJSON()),
    cards: document.querySelectorAll('.people-grid .profile-card').length,
    firstCards: [...document.querySelectorAll('.people-grid .profile-card')].slice(0, 6).map(card => card.textContent.trim()),
    viewport: { width: innerWidth, height: innerHeight },
  }));
  const metrics = (await cdp.send('Performance.getMetrics')).metrics;
  const sample = {
    label: build.label, profile: profile.name, iteration, cacheState, ...data,
    blockingMs: data.longtasks.reduce((sum, task) => sum + Math.max(0, task.duration - 50), 0),
    pageErrors: errors, failedRequests: failures,
    metrics: Object.fromEntries(metrics.filter(metric => ['JSHeapUsedSize', 'Nodes'].includes(metric.name)).map(metric => [metric.name, metric.value])),
  };
  if (errors.length || failures.length) throw Error('Unhealthy benchmark sample: ' + JSON.stringify({ errors, failures }));
  samples.push(sample);
  await writeFile(path.join(output, `${runLabel}-partial.json`), JSON.stringify(samples, null, 2) + '\n');
  console.log(JSON.stringify({ label: sample.label, profile: sample.profile, iteration, cacheState, fcp: sample.fcp, ready: sample.readyAt, imagesReady: sample.firstCardsImagesReadyAt, lcp: sample.lcp?.startTime, cards: sample.cards }));
  page.off('pageerror', errorListener); page.off('requestfailed', failureListener); page.off('response', responseListener);
}
try {
  for (const profile of profiles) for (let iteration = 1; iteration <= repeats; iteration++) {
    const order = iteration % 2 ? builds : [...builds].reverse();
    for (const build of order) {
      const context = await browser.newContext({ viewport: profile.viewport, deviceScaleFactor: 1, ignoreHTTPSErrors: http2, reducedMotion: 'no-preference', timezoneId: 'Europe/Berlin', serviceWorkers: 'block' });
      await context.addInitScript(observer);
      const page = await context.newPage();
      const cdp = await context.newCDPSession(page);
      await cdp.send('Network.enable');
      await cdp.send('Performance.enable');
      await cdp.send('Network.clearBrowserCache');
      await cdp.send('Emulation.setCPUThrottlingRate', { rate: profile.cpu });
      if (profile.network) await cdp.send('Network.emulateNetworkConditions', profile.network);
      await measure(build, profile, iteration, context, page, cdp, 'cold');
      if (process.env.BENCH_WARM !== '0') await measure(build, profile, iteration, context, page, cdp, 'warm');
      if (iteration === 1) {
        await page.screenshot({ path: path.join(output, `${runLabel}-${build.label}-${profile.name}.png`) });
        const nav = page.getByRole('navigation', { name: 'Main navigation', exact: true });
        await nav.getByRole('link', { name: 'Posts', exact: true }).click();
        await page.getByRole('button', { name: 'Like post', exact: true }).first().waitFor();
        await page.waitForLoadState('networkidle');
        const resources = await page.evaluate(() => performance.getEntriesByType('resource').map(entry => entry.toJSON()));
        await writeFile(path.join(output, `${runLabel}-${build.label}-${profile.name}-after-posts.json`), JSON.stringify(resources, null, 2) + '\n');
      }
      await context.close();
    }
  }
  await writeFile(path.join(output, `${runLabel}.json`), JSON.stringify({
    checkedAt: new Date().toISOString(), browser: browser.version(), repeats, profiles, live: process.env.BENCH_LIVE === '1', http2,
    method: `Exact deployed artifacts, SHA-1 verified, served from equivalent local ${http2 ? 'HTTPS/HTTP2' : 'HTTP/1.1'} servers with Brotli quality 5 for HTML/JS/CSS/SVG/JSON (live=1 uses public React alias instead). Browser cache cold then navigation with warmed asset caches (different benign query value); seeded identical fixture order, 72 generated people, alternating version order. FCP/LCP are lab observations. readyAt means DOM/layout presence only; firstCardsImagesReadyAt requires all images in the first six cards loaded. blockingMs is observed excess long-task time, not standard TBT. No recording/tracing; settled after card images, network idle and fonts. CPU/network emulation is approximate, not real-device field performance. Different implementation dates include product changes.`,
    builds: builds.map(({ label, id, inventoryHash }) => ({ label, id, inventoryHash })), samples,
  }, null, 2) + '\n');
} finally {
  await browser.close();
  for (const server of servers) server.close();
  if (certificates) await rm(certificates, { recursive: true, force: true });
}
