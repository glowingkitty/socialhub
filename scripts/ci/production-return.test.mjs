import assert from 'node:assert/strict';
import { spawnSync } from 'node:child_process';
import { chmodSync, existsSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';

const old = 'a'.repeat(40), failed = 'b'.repeat(40);

/** The dev-server half: `ssh` runs what it gets over stdin here, with tools that read stdin like the real ones may. */
function back(args, { image = old, health = '{"status":"ok"}' } = {}) {
  const root = mkdtempSync(join(tmpdir(), 'production-return-'));
  try {
    for (const folder of ['bin', 'run', 'etc', 'main/.local/production-deploy']) mkdirSync(join(root, folder), { recursive: true });
    const record = (name) => join(root, 'main/.local/production-deploy', name);
    writeFileSync(join(root, 'host'), '192.0.2.1\n');
    writeFileSync(join(root, 'etc/image.env'), `SOCIALHUB_IMAGE_TAG=web\nSOCIALHUB_BACKEND_IMAGE_TAG=${failed}\n`);
    writeFileSync(record(`${old}.verified`), 'then\n');
    writeFileSync(record(`${failed}.verified`), 'now\n');
    writeFileSync(join(root, 'calls'), '');
    const tool = (name, body) => { writeFileSync(join(root, 'bin', name), `#!/bin/bash\n${body}\n`); chmodSync(join(root, 'bin', name), 0o755); };
    tool('ssh', `while [[ "$1" != root@* ]]; do shift; done; echo "ssh $1" >> ${root}/calls; shift
sed 's#/etc/socialhub#${root}/etc#g; s#/run/socialhub#${root}/run/socialhub#g' | "$@"`);
    tool('docker', `cat >/dev/null; case "$*" in *State.Running*) echo "true false";; "image inspect"*) echo ${image};; *) echo sha256:1;; esac`);
    tool('socialhub-compose', `cat >/dev/null; [[ "$1" == ps ]] && echo container || echo "$*" >> ${root}/calls`);
    tool('curl', `echo '${health}'`);
    tool('sleep', ':');
    const run = spawnSync('bash', ['scripts/production-return.sh', ...args], { encoding: 'utf8', env: { ...process.env, PATH: `${root}/bin:${process.env.PATH}`, SOCIALHUB_MAIN_CHECKOUT: join(root, 'main'), SOCIALHUB_PRODUCTION_CUTOVER_CONFIG: join(root, 'host') } });
    return {
      code: run.status, out: run.stdout, err: run.stderr, calls: readFileSync(join(root, 'calls'), 'utf8').trim().split('\n'),
      env: readFileSync(join(root, 'etc/image.env'), 'utf8'),
      records: [`${old}.verified`, `${failed}.verified`, `${failed}.returned`].map((name) => existsSync(record(name))),
    };
  } finally { rmSync(root, { recursive: true, force: true }); }
}

test('the return over ssh sets the old tag, restarts server and worker only, and marks the release', () => {
  const { code, out, err, calls, env, records } = back(['run', old, failed]);
  assert.equal(code, 0, err);
  assert.deepEqual(calls, ['ssh root@192.0.2.1', 'up -d --no-deps server worker']);
  assert.equal(env, `SOCIALHUB_IMAGE_TAG=web\nSOCIALHUB_BACKEND_IMAGE_TAG=${old}\n`);
  assert.deepEqual(records, [true, false, true]);
  assert.match(out, /RETURNED to a{40}, healthy[\s\S]*PRODUCTION RETURNED/);
});

test('the check before a release changes nothing', () => {
  const { code, out, calls, env, records } = back(['check', old]);
  assert.equal(code, 0);
  assert.match(out, /way back open/);
  assert.deepEqual(calls, ['ssh root@192.0.2.1']);
  assert.match(env, /TAG=b{40}/);
  assert.deepEqual(records, [true, true, false]);
});

test('without the old image there is no way back, and nothing on the server changes', () => {
  for (const args of [['check', old], ['run', old, failed]]) {
    const { code, err, calls, env } = back(args, { image: '' });
    assert.notEqual(code, 0);
    assert.match(err, /NO WAY BACK/);
    if (args[0] === 'run') assert.match(err, /NOT RETURNED: nothing changed[^\n]*b{40} is STILL RUNNING/);
    assert.equal(calls.length, 1);
    assert.match(env, /TAG=b{40}/);
  }
});

test('an unhealthy server after the return is an error, and the release no longer counts', () => {
  const { code, err, records } = back(['run', old, failed], { health: '{"status":"down"}' });
  assert.notEqual(code, 0);
  assert.match(err, /NOT HEALTHY/);
  assert.match(err, /RETURN NOT CONFIRMED[^\n]*may STILL BE RUNNING/);
  assert.deepEqual(records, [true, false, true]);
});

test('wrong arguments never reach the server', () => {
  for (const args of [[], ['run', old], ['run', old, old], ['check', 'main'], ['check', old, failed]]) {
    const { code, calls } = back(args);
    assert.notEqual(code, 0);
    assert.deepEqual(calls, ['']);
  }
});
