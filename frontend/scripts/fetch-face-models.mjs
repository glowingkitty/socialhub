#!/usr/bin/env node
// Models for optional profile verification (docs/specs/profile-verification.md), fetched at build
// time into frontend/static/models/face/ (git-ignored) and served from SocialHub's own origin, so
// the browser never contacts a third party during a verification. Each file is SHA-256 pinned.
//
//   node scripts/fetch-face-models.mjs            # the liveness model (every build)
//   node scripts/fetch-face-models.mjs --real     # also the face-match model (real-backend build)
//   node scripts/fetch-face-models.mjs --optional # warn instead of failing (dev server)
//
// Licences: MediaPipe Face Landmarker, Apache-2.0 (Google); SFace, Apache-2.0 (OpenCV Zoo).
// See docs/reports/licence-agpl.md and docs/reports/media-inventory.md.
import { createHash } from "node:crypto";
import { mkdir, readFile, rename, writeFile } from "node:fs/promises";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = join(dirname(fileURLToPath(import.meta.url)), "..");
const dir = join(root, "static", "models", "face");
const MODELS = [
  {
    file: "face_landmarker.task",
    url: "https://storage.googleapis.com/mediapipe-models/face_landmarker/face_landmarker/float16/1/face_landmarker.task",
    sha256: "64184e229b263107bc2b804c6625db1341ff2bb731874b0bcc2fe6544e0bc9ff",
    real: false,
  },
  {
    file: "face_recognition_sface_2021dec.onnx",
    url: "https://huggingface.co/opencv/face_recognition_sface/resolve/main/face_recognition_sface_2021dec.onnx",
    sha256: "0ba9fbfa01b5270c96627c4ef784da859931e02f04419c829e83484087c34e79",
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
