import { createHash } from 'node:crypto';
import { copyFile, mkdir, readFile, readdir, stat, writeFile } from 'node:fs/promises';
import { homedir } from 'node:os';
import path from 'node:path';
import { fileURLToPath } from 'node:url';
import { brotliCompressSync, constants, gzipSync } from 'node:zlib';

// Read-only recovery of the exact deployed artifacts; no deployment or project mutation.
const root = fileURLToPath(new URL('../', import.meta.url));
const output = path.join(root, 'test-results/framework-benchmark');
const team = 'team_yATqE2bYTE2vD5Oa9RD5e7c5';
const projectId = 'prj_0yWfmvQLvqnaWMvT2E22d4FJraN8';
const versions = [
  { label: 'svelte', id: 'dpl_6utVzUZBGpi7ZU1i47vEYzaTMaTS', date: '2026-10-20' },
  { label: 'react-migration', id: 'dpl_FLMUVfm7fBsW14FJ1FJYkpq4k6Eu', date: '2026-10-24' },
  { label: 'react-current', id: 'dpl_4x5VmVQYKAi17sPj2dZWZ2cw3XXt', date: '2026-10-24' },
];
const auth = JSON.parse(await readFile(path.join(homedir(), '.local/share/com.vercel.cli/auth.json'), 'utf8'));
const sha = (data, algorithm = 'sha1') => createHash(algorithm).update(data).digest('hex');
async function get(route) {
  const response = await fetch(`https://api.vercel.com${route}?teamId=${team}`, {
    headers: { Authorization: `Bearer ${auth.token}` },
  });
  if (!response.ok) throw Error(`Vercel read API returned ${response.status}: ${route}`);
  return response.json();
}
function flatten(nodes, prefix = '') {
  return nodes.flatMap(node => node.type === 'directory'
    ? flatten(node.children || [], `${prefix}${node.name}/`)
    : [{ path: `${prefix}${node.name}`, uid: node.uid }]);
}
const available = new Map();
async function indexLocal(dir) {
  let names;
  try { names = await readdir(dir); } catch { return; }
  for (const name of names) {
    const file = path.join(dir, name);
    if ((await stat(file)).isDirectory()) await indexLocal(file);
    else available.set(sha(await readFile(file)), file);
  }
}
await mkdir(output, { recursive: true });
for (const directory of ['build', 'static', '.vercel/output/static', 'test-results/framework-benchmark/snapshots']) {
  await indexLocal(path.join(root, directory));
}
const project = await get(`/v9/projects/${projectId}`);
if (project.targets?.production?.id !== versions.at(-1).id) {
  throw Error('Production alias changed; update the candidate list before comparing.');
}
const all = [];
for (const version of versions) {
  const deployment = await get(`/v13/deployments/${version.id}`);
  if (deployment.projectId !== projectId || deployment.readyState !== 'READY') throw Error('Unexpected deployment.');
  const tree = await get(`/v6/deployments/${version.id}/files`);
  const prefix = 'src/.vercel/output/static/';
  const files = flatten(tree).filter(file => file.path.startsWith(prefix));
  const directory = path.join(output, 'snapshots', version.label);
  const inventory = [];
  let fetched = 0;
  for (let offset = 0; offset < files.length; offset += 4) {
    await Promise.all(files.slice(offset, offset + 4).map(async file => {
      const relative = file.path.slice(prefix.length);
      const destination = path.join(directory, relative);
      await mkdir(path.dirname(destination), { recursive: true });
      let bytes;
      const local = available.get(file.uid);
      if (local) {
        bytes = await readFile(local);
        if (local !== destination) await copyFile(local, destination);
      } else {
        const content = await get(`/v8/deployments/${version.id}/files/${file.uid}`);
        bytes = Buffer.from(content.data, 'base64');
        await writeFile(destination, bytes);
        available.set(file.uid, destination);
        fetched++;
      }
      if (sha(bytes) !== file.uid) throw Error(`Deployed file hash mismatch: ${relative}`);
      const code = /\.(js|css|html)$/.test(relative);
      inventory.push({
        path: relative, uid: file.uid, bytes: bytes.length,
        ...(code ? {
          gzip9Bytes: gzipSync(bytes, { level: 9 }).length,
          brotli5Bytes: brotliCompressSync(bytes, { params: { [constants.BROTLI_PARAM_QUALITY]: 5 } }).length,
        } : {}),
      });
    }));
  }
  inventory.sort((a, b) => a.path.localeCompare(b.path));
  const record = {
    ...version, url: `https://${deployment.url}`, directory: path.relative(root, directory),
    inventoryHash: sha(Buffer.from(JSON.stringify(inventory)), 'sha256'),
    files: inventory, totalBytes: inventory.reduce((sum, file) => sum + file.bytes, 0),
  };
  await writeFile(path.join(output, `${version.label}-inventory.json`), JSON.stringify(record, null, 2) + '\n');
  all.push(record);
  console.log(JSON.stringify({ label: version.label, files: inventory.length, totalBytes: record.totalBytes, fetchedFromAPI: fetched }));
}
await writeFile(path.join(output, 'builds.json'), JSON.stringify({
  capturedAt: new Date().toISOString(), currentAlias: 'https://socialhub-ui-demo.vercel.app',
  method: 'Exact deployed static files recovered by authenticated read API, with SHA-1 checked against each deployment file UID. Existing local files reused only on identical SHA-1. No settings or deployments changed.',
  builds: all,
}, null, 2) + '\n');
