import assert from 'node:assert/strict';
import { test } from 'node:test';
import { outside } from './hotfix-check.mjs';

test('a server fix on main may only touch code and tests of the server crate', () => {
  assert.deepEqual(outside(['crates/socialhub-server/src/social.rs', 'crates/socialhub-server/tests/blocks.rs']), []);
  const others = ['crates/socialhub-client-core/src/lib.rs', 'frontend/src/App.tsx', 'apple/project.yml', 'Cargo.lock', 'crates/socialhub-server/migrations/0140.sql', 'crates/socialhub-server/Cargo.toml', 'scripts/ci/submit.mjs'];
  assert.deepEqual(outside(others), others);
});
