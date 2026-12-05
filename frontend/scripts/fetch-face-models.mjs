#!/usr/bin/env node
// Models for optional profile verification (docs/specs/profile-verification.md "Models"), served
// from SocialHub's own origin (frontend/static/models/face/, git-ignored), so the browser never
// contacts a third party during a verification. Each file is SHA-256 pinned.
//
//   node scripts/fetch-face-models.mjs            # YuNet, the face detector (every build)
//   node scripts/fetch-face-models.mjs --real     # also require the packed SFace model
//   node scripts/fetch-face-models.mjs --optional # warn instead of failing (dev server)
//
// The packed SFace model is not downloaded here: `scripts/build-face.sh` makes it from the pinned
// original with `face-pack` (Rust). This script only checks it.
//
// Licences: YuNet, MIT (OpenCV Zoo); SFace, Apache-2.0 (OpenCV Zoo).
// See docs/reports/licence-agpl.md and docs/reports/media-inventory.md.
import { createHash } from "node:crypto";
import { mkdir, readFile, rename, writeFile } from "node:fs/promises";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const dir = join(root, "static", "models", "face");
const MODELS = [
  {
    file: "face_detection_yunet_2023mar.onnx",
    url: "https://huggingface.co/opencv/face_detection_yunet/resolve/main/face_detection_yunet_2023mar.onnx",
    sha256: "8f2383e4dd3cfbb4553ea8718107fc0423210dc964f9f4280604804ed2552fa4",
    real: false,
  },
  {
    // Made by scripts/build-face.sh (face-pack); checked here, never downloaded.
    file: "face_recognition_sface_2021dec.shface",
    sha256: "5c1411d36a59b7400cb5e819d2fe9e9665601e697b71475e809efe9efa820b96",
    real: true,
  },
];

const args = new Set(process.argv.slice(2));
const real = args.has("--real") || process.env.VITE_BACKEND_MODE === "real";
const optional = args.has("--optional");
const sha = (bytes) => createHash("sha256").update(bytes).digest("hex");

await mkdir(dir, { recursive: true });
let failed = false;
for (const model of MODELS.filter((m) => real || !m.real)) {
  const path = join(dir, model.file);
  try {
    const existing = await readFile(path).catch(() => null);
    if (existing && sha(existing) === model.sha256) continue;
    if (!model.url) throw new Error(existing ? "SHA-256 mismatch: run ../scripts/build-face.sh" : "missing: run ../scripts/build-face.sh");
    const response = await fetch(model.url);
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    const bytes = Buffer.from(await response.arrayBuffer());
    const got = sha(bytes);
    if (got !== model.sha256) throw new Error(`SHA-256 mismatch: ${got}`);
    await writeFile(`${path}.part`, bytes);
    await rename(`${path}.part`, path);
    console.log(`face model: ${model.file} (${(bytes.length / 1048576).toFixed(1)} MB)`);
  } catch (error) {
    failed = true;
    console[optional ? "warn" : "error"](`face model ${model.file}: ${error.message}`);
  }
}
if (failed && !optional) process.exit(1);
