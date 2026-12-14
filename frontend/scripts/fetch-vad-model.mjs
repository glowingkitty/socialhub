#!/usr/bin/env node
// The voice activity model that finds long pauses in a voice message before it is sent
// (docs/specs/chat-files.md "Pauses", crates/socialhub-vad): Silero VAD, 16 kHz model, MIT
// (Silero Team; docs/reports/licence-agpl.md). Served from SocialHub's own origin
// (frontend/static/models/vad/, git-ignored) and bundled into the Apple app
// (apple/SocialHub/Resources/VoiceModels/, git-ignored) so no device contacts a third party for
// it. SHA-256 pinned; the same pin is socialhub_vad::MODEL_SHA256.
//
//   node scripts/fetch-vad-model.mjs [--optional] [--out DIR]
import { createHash } from "node:crypto";
import { mkdir, readFile, rename, writeFile } from "node:fs/promises";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

export const VAD_MODEL = {
  file: "silero_vad_16k_op15.onnx",
  url: "https://raw.githubusercontent.com/snakers4/silero-vad/446da2ad95fc90d67a3b12e12ea3f5410b9b3ec4/src/silero_vad/data/silero_vad_16k_op15.onnx",
  sha256: "59892301a48e373121ff29ef512598b4e5ff7ebba1a461e05d490fb3c21b354b",
  bytes: 1_250_932,
};

const outAt = process.argv.indexOf("--out");
const dir = outAt > 0 ? resolve(process.argv[outAt + 1]) : join(dirname(fileURLToPath(import.meta.url)), "..", "static", "models", "vad");
const optional = process.argv.includes("--optional");
const sha = (bytes) => createHash("sha256").update(bytes).digest("hex");
const path = join(dir, VAD_MODEL.file);
try {
  await mkdir(dir, { recursive: true });
  const existing = await readFile(path).catch(() => null);
  if (!existing || sha(existing) !== VAD_MODEL.sha256) {
    const response = await fetch(VAD_MODEL.url);
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    const bytes = Buffer.from(await response.arrayBuffer());
    const got = sha(bytes);
    if (got !== VAD_MODEL.sha256) throw new Error(`SHA-256 mismatch: ${got}`);
    await writeFile(`${path}.part`, bytes);
    await rename(`${path}.part`, path);
    console.log(`vad model: ${VAD_MODEL.file} (${(bytes.length / 1048576).toFixed(2)} MB)`);
  }
} catch (error) {
  console[optional ? "warn" : "error"](`vad model: ${error.message}`);
  if (!optional) process.exit(1);
}
