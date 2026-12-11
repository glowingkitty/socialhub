#!/usr/bin/env node
// The Whistle model for rough browser transcripts (docs/specs/voice-transcription.md "Web"),
// served from SocialHub's own origin (frontend/static/models/whistle/, git-ignored) so the
// browser never contacts a third party for it. SHA-256 pinned to the revision whistle-rust was
// tested against (crates/socialhub-whistle). Licence: Apache-2.0, Cactus Compute, Inc.
// (docs/reports/licence-agpl.md).
//
//   node scripts/fetch-whistle-model.mjs             # fail when it cannot be fetched
//   node scripts/fetch-whistle-model.mjs --optional  # warn instead (dev server, demo builds)
import { createHash } from "node:crypto";
import { mkdir, readFile, rename, writeFile } from "node:fs/promises";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

export const WHISTLE_MODEL = {
  file: "whistle.cact",
  url: "https://huggingface.co/Cactus-Compute/whistle/resolve/741118687e1f008f06d1351a402a731274789790/whistle.cact",
  sha256: "b6e02f048568ac5d01a2042556c658061e699acbc0aa2a1439f52f3d461dffeb",
  bytes: 16_919_407,
};

const dir = join(dirname(fileURLToPath(import.meta.url)), "..", "static", "models", "whistle");
const optional = process.argv.includes("--optional");
const sha = (bytes) => createHash("sha256").update(bytes).digest("hex");
const path = join(dir, WHISTLE_MODEL.file);
try {
  await mkdir(dir, { recursive: true });
  const existing = await readFile(path).catch(() => null);
  if (!existing || sha(existing) !== WHISTLE_MODEL.sha256) {
    const response = await fetch(WHISTLE_MODEL.url);
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    const bytes = Buffer.from(await response.arrayBuffer());
    const got = sha(bytes);
    if (got !== WHISTLE_MODEL.sha256) throw new Error(`SHA-256 mismatch: ${got}`);
    await writeFile(`${path}.part`, bytes);
    await rename(`${path}.part`, path);
    console.log(`whistle model: ${WHISTLE_MODEL.file} (${(bytes.length / 1048576).toFixed(1)} MB)`);
  }
} catch (error) {
  console[optional ? "warn" : "error"](`whistle model: ${error.message}`);
  if (!optional) process.exit(1);
}
