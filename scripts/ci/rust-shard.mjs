// Splits the workspace's Rust tests over several machines (Marco, 24 Dec 2026: the full server check took
// 57 minutes, 52 of them running 131 programs one after another).
//
//   cargo metadata --format-version 1 --no-deps | node scripts/ci/rust-shard.mjs 2/6
//     prints the `cargo test --workspace` arguments of this share, one share per line
//
// The list comes from Cargo, so a new test file is in a share by itself. Every target is in exactly one
// share. Share 1 also takes what needs browsers, the crypto WASM or the voice clips: browser.rs, the
// voice-pause tests and all unit and doc tests. scripts/ci/rust-weights.json holds measured seconds; it only
// balances the shares, a missing entry counts as 15 s. "unit tests" also carries the longer set-up of share 1.
import { readFileSync } from 'node:fs';
import { pathToFileURL } from 'node:url';

export function targets(metadata) {
  const names = new Map();
  for (const pack of metadata.packages) {
    for (const target of pack.targets) {
      if (!target.kind.includes('test') || target.test === false) continue;
      const special = target.name === 'browser' || pack.name === 'socialhub-vad';
      names.set(target.name, (names.get(target.name) ?? false) || special);
    }
  }
  return [...names].map(([name, special]) => ({ name, special })).sort((a, b) => a.name.localeCompare(b.name));
}

export function shares(list, count, weights = {}) {
  const weigh = (name) => weights[name] ?? 15;
  const out = Array.from({ length: count }, () => ({ seconds: 0, names: [] }));
  const add = (share, name) => { share.names.push(name); share.seconds += weigh(name); };
  out[0].seconds += weights['unit tests'] ?? 60;
  for (const { name } of list.filter((target) => target.special)) add(out[0], name);
  for (const { name } of list.filter((target) => !target.special).sort((a, b) => weigh(b.name) - weigh(a.name) || a.name.localeCompare(b.name))) {
    add(out.reduce((least, share) => (share.seconds < least.seconds ? share : least)), name);
  }
  return out;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  const [, index, count] = process.argv[2]?.match(/^([1-9]\d*)\/([1-9]\d*)$/)?.map(Number) ?? [];
  if (!index || index > count) throw new Error('usage: rust-shard.mjs INDEX/COUNT < cargo metadata');
  const list = targets(JSON.parse(readFileSync(0, 'utf8')));
  if (!list.length) throw new Error('Cargo lists no test targets');
  const share = shares(list, count, JSON.parse(readFileSync('scripts/ci/rust-weights.json', 'utf8')))[index - 1];
  if (index > 1 && !share.names.length) throw new Error(`Share ${index}/${count} is empty`);
  console.error(`share ${index}/${count}: ${share.names.length} of ${list.length} test files, about ${Math.round(share.seconds / 60)} min`);
  console.log(share.names.map((name) => `--test ${name}`).join(' '));
}
