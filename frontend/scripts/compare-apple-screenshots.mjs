// Compares native iOS simulator screenshots with the web reference at the same point size.
//
//   node frontend/scripts/compare-apple-screenshots.mjs --web <dir> --native <dir> --out <dir>
//
// <web>: output of apple-reference.mjs (iphone-light-people.png, …).
// <native>: exported XCTest attachments; names start with the same state name
// ("iphone-light-people_0_<uuid>.png" is accepted). The native status bar (top 54pt on iPhone,
// 24pt on iPad) is masked because the web capture has none.
//
// Writes side-by-side images (web | native | difference) and summary.md with the share of
// differing pixels per state. Report-only: visual drift is a warning, not a failure, until a
// state is promoted with a reviewed tolerance (see apple/AGENTS.md "Parity").
import { chromium } from "@playwright/test";
import { mkdir, readdir, readFile, writeFile } from "node:fs/promises";
import path from "node:path";

const args = process.argv.slice(2);
const option = (name) => {
  const index = args.indexOf(`--${name}`);
  if (index < 0) throw new Error(`--${name} is required`);
  return path.resolve(args[index + 1]);
};
const webDir = option("web"), nativeDir = option("native"), outDir = option("out");
await mkdir(outDir, { recursive: true });

const stateOf = (file) => file.replace(/\.png$/i, "").replace(/_\d+_[0-9A-Fa-f-]{36}$/, "");
const webFiles = new Map((await readdir(webDir)).filter((f) => f.endsWith(".png")).map((f) => [stateOf(f), f]));
const nativeFiles = new Map();
const walk = async (dir) => {
  for (const entry of await readdir(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) await walk(full);
    else if (entry.name.endsWith(".png")) nativeFiles.set(stateOf(entry.name), full);
  }
};
await walk(nativeDir);

const browser = await chromium.launch();
const page = await browser.newPage();
const rows = [];
try {
  for (const [state, nativeFile] of [...nativeFiles].sort()) {
    const webFile = webFiles.get(state);
    if (!webFile) {
      rows.push({ state, note: "no web reference" });
      continue;
    }
    const web = (await readFile(path.join(webDir, webFile))).toString("base64");
    const native = (await readFile(nativeFile)).toString("base64");
    const result = await page.evaluate(async ({ web, native, ipad }) => {
      const load = (b64) => new Promise((resolve, reject) => {
        const image = new Image();
        image.onload = () => resolve(image);
        image.onerror = reject;
        image.src = `data:image/png;base64,${b64}`;
      });
      const [a, b] = await Promise.all([load(web), load(native)]);
      const width = Math.min(a.width, b.width), height = Math.min(a.height, b.height);
      const scale = a.width / (ipad ? 820 : 402);
      const mask = Math.round((ipad ? 24 : 54) * scale);
      const pixels = (image) => {
        const canvas = new OffscreenCanvas(width, height);
        const context = canvas.getContext("2d");
        context.drawImage(image, 0, 0, width, height, 0, 0, width, height);
        return context.getImageData(0, 0, width, height);
      };
      const pa = pixels(a), pb = pixels(b);
      const diff = new ImageData(width, height);
      let differing = 0, counted = 0;
      for (let y = 0; y < height; y++) {
        for (let x = 0; x < width; x++) {
          const i = (y * width + x) * 4;
          if (y < mask) { diff.data.set([128, 128, 128, 255], i); continue; }
          counted++;
          const delta = Math.max(Math.abs(pa.data[i] - pb.data[i]), Math.abs(pa.data[i + 1] - pb.data[i + 1]), Math.abs(pa.data[i + 2] - pb.data[i + 2]));
          const off = delta > 40;
          if (off) differing++;
          const grey = (pa.data[i] + pa.data[i + 1] + pa.data[i + 2]) / 3;
          diff.data.set(off ? [230, 40, 60, 255] : [grey * 0.4 + 150, grey * 0.4 + 150, grey * 0.4 + 150, 255], i);
        }
      }
      const out = new OffscreenCanvas(width * 3, height);
      const context = out.getContext("2d");
      context.drawImage(a, 0, 0);
      context.drawImage(b, width, 0);
      context.putImageData(diff, width * 2, 0);
      const blob = await out.convertToBlob({ type: "image/png" });
      const bytes = new Uint8Array(await blob.arrayBuffer());
      let binary = "";
      for (let i = 0; i < bytes.length; i += 0x8000) binary += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
      return { percent: (differing / Math.max(counted, 1)) * 100, size: `${a.width}×${a.height} vs ${b.width}×${b.height}`, png: btoa(binary) };
    }, { web, native, ipad: state.startsWith("ipad") });
    await writeFile(path.join(outDir, `${state}.png`), Buffer.from(result.png, "base64"));
    rows.push({ state, percent: result.percent, size: result.size });
  }
} finally {
  await browser.close();
}

const missingNative = [...webFiles.keys()].filter((state) => !nativeFiles.has(state)).sort();
const lines = [
  "## Native vs web screenshots",
  "",
  "Share of pixels that differ clearly (any channel > 40/255), status bar masked. Report-only.",
  "",
  "| State | Differing pixels | Sizes |",
  "| --- | ---: | --- |",
  ...rows.map((row) => (row.note ? `| ${row.state} | ${row.note} | |` : `| ${row.state} | ${row.percent.toFixed(1)}% | ${row.size} |`)),
  "",
  missingNative.length ? `Web states without a native screenshot yet: ${missingNative.join(", ")}` : "Every web state has a native screenshot.",
  "",
];
await writeFile(path.join(outDir, "summary.md"), lines.join("\n"));
console.log(lines.join("\n"));
