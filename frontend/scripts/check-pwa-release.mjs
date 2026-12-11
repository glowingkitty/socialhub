import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";

const [origin, localBuild] = process.argv.slice(2);
if (!origin || !localBuild) throw new Error("Usage: node check-pwa-release.mjs <origin> <build directory>");
const { version } = JSON.parse(await readFile(localBuild + "/pwa/version.json", "utf8"));
const read = async (path, type, cacheControl) => {
  const response = await fetch(new URL(path, origin), { cache: "no-store", signal: AbortSignal.timeout(10_000) });
  assert.equal(response.status, 200, path);
  assert.ok(response.headers.get("content-type")?.includes(type), path + " content type");
  assert.equal(response.headers.get("cache-control"), cacheControl, path + " cache control");
  return response;
};
for (const path of ["/", "/index.html", "/connect", "/legal/privacy"]) {
  const response = await read(path, "text/html", "no-store");
  assert.ok((await response.text()).includes(`name="socialhub-build" content="${version}"`), path + " build");
}
const probe = await read("/pwa/version.json", "application/json", "no-store");
assert.equal((await probe.json()).version, version);
const manifest = await read("/pwa/manifest.webmanifest", "json", "no-store");
assert.equal((await manifest.json()).display, "standalone");
await read("/reminder-sw.js", "javascript", "no-store");
const document = await readFile(localBuild + "/index.html", "utf8");
const entry = document.match(/src="(\/assets\/[^"]+\.js)"/)?.[1];
assert.ok(entry, "Missing content-hashed entry chunk");
await read(entry, "javascript", "public, max-age=31536000, immutable");
const missing = await fetch(new URL("/assets/missing-cdf820fd.js", origin), { signal: AbortSignal.timeout(10_000) });
assert.equal(missing.status, 404);
console.log(`PWA headers and revision match on ${new URL(origin).origin} (${version.slice(0, 12)})`);
