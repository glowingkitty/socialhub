import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { chmodSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';

const script = readFileSync('infra/hetzner/deploy-backend.sh', 'utf8');
const revision = 'a'.repeat(40);

/** Runs the script as production-deploy.sh does, over stdin, with a `socialhub-compose` that reads its stdin. */
function deploy(text) {
  const root = mkdtempSync(join(tmpdir(), 'deploy-backend-'));
  try {
    for (const folder of ['bin', 'opt', 'run', 'etc']) mkdirSync(join(root, folder));
    writeFileSync(join(root, 'opt/compose.yaml'), 'image: ${SOCIALHUB_BACKEND_IMAGE_TAG}\n');
    writeFileSync(join(root, 'etc/image.env'), 'OTHER=1\nSOCIALHUB_BACKEND_IMAGE_TAG=old\n');
    const tool = (name, body) => { writeFileSync(join(root, 'bin', name), `#!/bin/bash\n${body}\n`); chmodSync(join(root, 'bin', name), 0o755); };
    tool('docker', `echo ${revision}`);
    tool('socialhub-compose', `cat >/dev/null; echo "$1 $SOCIALHUB_BACKEND_IMAGE_TAG" >> ${root}/calls`);
    const local = text.replaceAll('/opt/socialhub', `${root}/opt`).replaceAll('/run/socialhub', `${root}/run/socialhub`).replaceAll('/etc/socialhub', `${root}/etc`);
    execFileSync('bash', ['-s', '--', revision], { input: local, env: { ...process.env, PATH: `${root}/bin:${process.env.PATH}` } });
    return { calls: readFileSync(join(root, 'calls'), 'utf8').trim().split('\n'), env: readFileSync(join(root, 'etc/image.env'), 'utf8') };
  } finally { rmSync(root, { recursive: true, force: true }); }
}

test('a deploy sent over ssh migrates, writes the new tag and starts the new version', () => {
  const { calls, env } = deploy(script);
  assert.deepEqual(calls, [`run ${revision}`, `up ${revision}`]);
  assert.equal(env, `OTHER=1\nSOCIALHUB_BACKEND_IMAGE_TAG=${revision}\n`);
});

test('without /dev/null the rest of the script is lost, which this test would notice', () => {
  const { calls, env } = deploy(script.replaceAll(' </dev/null', ''));
  assert.deepEqual(calls, [`run ${revision}`]);
  assert.match(env, /TAG=old/);
});
