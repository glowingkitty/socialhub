import assert from "node:assert/strict";
import { readdir, readFile, stat } from "node:fs/promises";
import { join } from "node:path";

const root = process.argv[2] ?? "build";
const modelLimit = 30_000_000;
const forbidden = /supertonic/i;

for (const entry of await readdir(root, { recursive: true, withFileTypes: true })) {
  if (!entry.isFile()) continue;
  const path = join(entry.parentPath, entry.name);
  assert.doesNotMatch(path, forbidden, path);
  if (/\.(?:m?js|css|json|html|map|webmanifest)$/i.test(path)) {
    assert.ok(!forbidden.test(await readFile(path, "utf8")), `${path} references the native speech model`);
  }
  if (/\.(?:onnx|cact|tflite|traineddata)(?:\.gz)?$/i.test(path)) {
    assert.ok((await stat(path)).size <= modelLimit, `${path} exceeds 30 MB`);
  }
}
