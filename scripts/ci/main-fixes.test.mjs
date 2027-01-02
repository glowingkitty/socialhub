import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import test from 'node:test';
import { bringWebFixes } from './main-fixes.mjs';

/** A checkout on dev's candidate; `main` changed `onMain` of the two files. */
function repository(t, onMain) {
  const cwd = mkdtempSync(join(tmpdir(), 'main-fixes-'));
  t.after(() => rmSync(cwd, { recursive: true, force: true }));
  const git = (...args) => execFileSync('git', ['-c', 'user.name=Test', '-c', 'user.email=test@example.org', ...args], { cwd, encoding: 'utf8', stdio: 'pipe' }).trim();
  const write = (file, text) => { writeFileSync(join(cwd, file), text); git('add', file); };
  git('init', '--quiet', '-b', 'main');
  write('a', 'one\n'); write('b', 'one\n'); git('commit', '--quiet', '-m', 'start');
  git('checkout', '--quiet', '-b', 'dev'); write('a', 'dev\n'); git('commit', '--quiet', '-m', 'dev');
  git('checkout', '--quiet', 'main'); write(onMain, 'main\n'); git('commit', '--quiet', '-m', 'fix');
  git('checkout', '--quiet', '--detach', 'dev');
  return { git, cwd };
}

test('web fixes on main come along by themselves, once', (t) => {
  const { git } = repository(t, 'b');
  assert.equal(bringWebFixes({ git, main: 'main', onlyWebFixes: true }), 'merged');
  assert.equal(git('show', 'HEAD:b'), 'main');
  assert.equal(git('show', 'HEAD:a'), 'dev');
  assert.equal(bringWebFixes({ git, main: 'main', onlyWebFixes: true }), 'contained');
});

test('a conflict leaves the candidate as it was and names the file', (t) => {
  const { git } = repository(t, 'a');
  const before = git('rev-parse', 'HEAD');
  assert.deepEqual(bringWebFixes({ git, main: 'main', onlyWebFixes: true }), { conflict: ['a'] });
  assert.equal(git('rev-parse', 'HEAD'), before);
  assert.equal(git('status', '--porcelain'), '');
});

test('anything else on main, or unsaved work, is left alone', (t) => {
  const { git, cwd } = repository(t, 'b');
  assert.equal(bringWebFixes({ git, main: 'main', onlyWebFixes: false }), 'other');
  writeFileSync(join(cwd, 'a'), 'unsaved\n');
  assert.equal(bringWebFixes({ git, main: 'main', onlyWebFixes: true }), 'dirty');
});
