import { createHash } from "node:crypto";
import { cp, mkdir, readFile, rename, writeFile } from "node:fs/promises";

const assets = new URL("../static/models/private-photo/", import.meta.url);
const models = [
  ["face_detect.tflite", "face", "v1.0.0", "aad0ffd6ed15e17a152e810fb9f2056938437044db277df01bd741c8c8113343"],
  ["moderator.tflite", "moderator", "v1.1.0", "e507ed5fb0d95ede016c2dc45feb6bb34e1251d80999483332d13df66ea0f3e4"],
];
const hash = (bytes) => createHash("sha256").update(bytes).digest("hex");
await mkdir(assets, { recursive: true });

for (const [file, model, revision, digest] of models) {
  const destination = new URL(file, assets);
  const existing = await readFile(destination).catch(() => null);
  if (existing && hash(existing) === digest) continue;

  const response = await fetch(`https://huggingface.co/desert-ant-labs/${model}/resolve/${revision}/${file}`, {
    signal: AbortSignal.timeout(90_000),
  });
  if (!response.ok) throw new Error(`${file}: HTTP ${response.status}`);
  const bytes = Buffer.from(await response.arrayBuffer());
  if (hash(bytes) !== digest) throw new Error(`${file}: model checksum mismatch`);
  const temporary = new URL(`${file}.${process.pid}.part`, assets);
  await writeFile(temporary, bytes, { flag: "wx" });
  await rename(temporary, destination);
}

const liteRt = new URL("../node_modules/@litertjs/core/wasm/", import.meta.url);
const runtime = "litert_wasm_compat_internal";
await mkdir(new URL("litert/", assets), { recursive: true });
await cp(new URL(`${runtime}.wasm`, liteRt), new URL(`litert/${runtime}.wasm`, assets));
// LiteRT publishes its Apache-2.0 loader as a classic script. Export the same
// factory for the module worker. The SDK and its licence code are unmodified.
const loader = await readFile(new URL(`${runtime}.js`, liteRt), "utf8");
await writeFile(new URL(`litert/${runtime}.js`, assets), `${loader}\nexport default ModuleFactory;\n`);
