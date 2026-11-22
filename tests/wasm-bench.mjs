// Times the shared Rust crypto compiled to WASM in headless Chromium (the web client's path).
// Run in the bench CI workflow after scripts/build-crypto.sh:  node tests/wasm-bench.mjs
// Writes target/bench/wasm.json and appends a table to $GITHUB_STEP_SUMMARY when set.
import { createServer } from 'node:http';
import { readFile, writeFile, mkdir, appendFile } from 'node:fs/promises';
import { extname, join, normalize } from 'node:path';
import { chromium } from '../frontend/node_modules/@playwright/test/index.mjs';

const root = new URL('../web/', import.meta.url).pathname;
const types = { '.js': 'text/javascript', '.wasm': 'application/wasm', '.html': 'text/html' };
const server = createServer(async (req, res) => {
  const path = normalize(join(root, new URL(req.url, 'http://x').pathname));
  if (!path.startsWith(root)) return res.writeHead(403).end();
  try {
    const body = await readFile(path.endsWith('/') ? join(path, 'index.html') : path);
    res.writeHead(200, { 'content-type': types[extname(path)] ?? 'application/octet-stream' }).end(body);
  } catch {
    res.writeHead(404).end();
  }
});
await new Promise(r => server.listen(0, '127.0.0.1', r));
const base = `http://127.0.0.1:${server.address().port}`;
const browser = await chromium.launch({ headless: true });
const page = await browser.newPage();
await page.goto(`${base}/crypto/socialhub_crypto.js`);
const rows = await page.evaluate(async base => {
  const m = await import(`${base}/crypto/socialhub_crypto.js`);
  await m.default();
  const call = (op, args = {}) => JSON.parse(m.crypto_request(JSON.stringify({ op, ...args })));
  const time = (n, f) => { const t = performance.now(); for (let i = 0; i < n; i++) f(i); return (performance.now() - t) / n; };
  const out = [];
  const add = (metric, scale, value, unit) => out.push({ scenario: 'crypto (WASM, Chromium)', metric, scale, value: Math.round(value * 100) / 100, unit });
  const recv = call('receiving_keypair');
  const sign = call('signing_keypair');
  const key = call('random_key').key;
  const context = { purpose: 'audience-grant', author_id: 'a', recipient_id: 'b', epoch_id: 'e' };
  let grant;
  add('grant wrap (HPKE) per recipient', 1000, time(1000, () => { grant = call('grant_wrap', { public_key: recv.public_key, key, context }); }) * 1000, 'µs');
  add('grant open (HPKE)', 1000, time(1000, () => call('grant_open', { private_key: recv.private_key, grant, context })) * 1000, 'µs');
  const message = { context, grant };
  let sig;
  add('Ed25519 sign grant packet', 1000, time(1000, () => { sig = call('sign', { private_key: sign.private_key, message }).signature; }) * 1000, 'µs');
  add('Ed25519 verify grant packet', 1000, time(1000, () => call('verify', { public_key: sign.public_key, message, signature: sig })) * 1000, 'µs');
  add('rotation crypto for 1,000 recipients (wrap + sign)', 1000, time(1, () => { for (let i = 0; i < 1000; i++) { const g = call('grant_wrap', { public_key: recv.public_key, key, context }); call('sign', { private_key: sign.private_key, message: { context, grant: g } }); } }), 'ms');
  for (const len of [100, 2000, 16000]) {
    const plaintext = btoa('x'.repeat(len));
    let env;
    add('seal via JSON/base64 API', len, time(500, () => { env = call('seal', { key, plaintext, context }); }) * 1000, 'µs');
    add('open via JSON/base64 API', len, time(500, () => call('open', { key, envelope: env, context })) * 1000, 'µs');
  }
  const wrapper = call('password_wrap', { key, password: 'correct horse battery staple 2026', context });
  add('password unwrap (Argon2id 64 MiB) at login', 1, time(1, () => call('password_unwrap', { wrapper, password: 'correct horse battery staple 2026', context })), 'ms');
  const k = crypto.getRandomValues(new Uint8Array(32));
  const prefix = crypto.getRandomValues(new Uint8Array(15));
  const chunk = new Uint8Array(1 << 20).fill(7);
  const ctx = JSON.stringify({ object_id: 'o' });
  let sealed;
  const seal = time(20, i => { sealed = m.media_chunk(true, k, prefix, ctx, BigInt(i), false, chunk); });
  add('media: encrypt 1 MiB chunk (byte API)', 1, (1) / (seal / 1000), 'MiB/s');
  const open = time(20, () => m.media_chunk(false, k, prefix, ctx, 19n, false, sealed));
  add('media: decrypt 1 MiB chunk (byte API)', 1, 1 / (open / 1000), 'MiB/s');
  return out;
}, base);
await browser.close();
server.close();
const dir = new URL('../target/bench/', import.meta.url).pathname;
await mkdir(dir, { recursive: true });
await writeFile(join(dir, 'wasm.json'), JSON.stringify({ rows }, null, 2));
const table = ['| Scenario | n | Metric | Value |', '| --- | ---: | --- | ---: |', ...rows.map(r => `| ${r.scenario} | ${r.scale} | ${r.metric} | ${r.value} ${r.unit} |`)].join('\n');
console.log(table);
if (process.env.GITHUB_STEP_SUMMARY) await appendFile(process.env.GITHUB_STEP_SUMMARY, `\n## WASM benchmarks\n\n${table}\n`);
