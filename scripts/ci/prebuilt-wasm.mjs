// The face and voice pause WASM modules, built once per state of their sources (25 Dec 2026). They took 10
// of the 18 set-up minutes of every web part of a release check, so parts hit the 20-minute limit before
// their tests ran. The key covers everything that goes into them; another key builds them anew.
//
//   node scripts/ci/prebuilt-wasm.mjs COMMIT   builds them when missing and prints the archive's path
import { execFileSync } from 'node:child_process';
import { createHash } from 'node:crypto';
import { copyFileSync, existsSync, mkdirSync, mkdtempSync, renameSync, rmSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { pathToFileURL } from 'node:url';

/** Where a test version carries the archive; scripts/e2b/suite.sh unpacks it instead of building. */
export const archivePath = 'tests/prebuilt-wasm.tar.gz';
export const inputs = ['.cargo', 'Cargo.lock', 'Cargo.toml', 'crates/socialhub-face', 'crates/socialhub-vad', 'rust-toolchain.toml',
  'scripts/build-face.sh', 'scripts/build-vad.sh', 'scripts/cargo.sh', 'scripts/pack-face-model.sh'];

/** `tree`: the lines of `git ls-tree COMMIT -- inputs`. */
export const keyOf = (tree) => {
  const lines = tree.split('\n').filter(Boolean).sort();
  for (const needed of inputs.filter((path) => path !== '.cargo')) {
    if (!lines.some((line) => line.endsWith(`\t${needed}`))) throw new Error(`prebuilt-wasm: ${needed} is missing`);
  }
  return createHash('sha256').update(lines.join('\n')).digest('hex').slice(0, 32);
};

export function prebuiltWasm(commit, state, log = console.log) {
  const key = keyOf(execFileSync('git', ['ls-tree', commit, '--', ...inputs], { encoding: 'utf8' }));
  const folder = join(state, 'prebuilt-wasm');
  const archive = join(folder, `${key}.tar.gz`);
  if (existsSync(archive)) return archive;
  log(`Face and voice pause WASM: new sources (${key}), building once`);
  const out = mkdtempSync(join(tmpdir(), 'prebuilt-wasm-'));
  try {
    execFileSync('scripts/e2b.sh', ['--revision', commit, '--timeout', '1200', '--proof-dir', out, 'shell', '--', 'bash', '-c', PACK], { stdio: ['ignore', 2, 2] });
    mkdirSync(folder, { recursive: true, mode: 0o700 });
    copyFileSync(join(out, 'prebuilt-wasm.tar.gz'), `${archive}.part`);
    renameSync(`${archive}.part`, archive);
  } finally { rmSync(out, { recursive: true, force: true }); }
  return archive;
}

export const PACK = `set -euo pipefail
version="$(awk '/^name = "wasm-bindgen"$/ { getline; gsub(/version = |"/, ""); print; exit }' Cargo.lock)"
mkdir -p "$HOME/.local/wasm-bindgen"
curl -fsSL "https://github.com/wasm-bindgen/wasm-bindgen/releases/download/$version/wasm-bindgen-$version-x86_64-unknown-linux-musl.tar.gz" | tar -xz --strip-components=1 -C "$HOME/.local/wasm-bindgen"
export SOCIALHUB_WASM_BINDGEN="$HOME/.local/wasm-bindgen/wasm-bindgen"
rustup target add wasm32-unknown-unknown
scripts/build-face.sh
scripts/build-vad.sh
tar -czf "$SOCIALHUB_OUT/prebuilt-wasm.tar.gz" frontend/src/lib/verification/generated frontend/src/lib/voice-pauses-wasm/generated frontend/static/models/face`;

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const { state } = await import('./github.mjs');
  console.log(prebuiltWasm(process.argv[2] ?? 'HEAD', state, (text) => console.error(text)));
}
