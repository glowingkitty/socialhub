import { execFileSync, spawn } from 'node:child_process';
import { homedir } from 'node:os';
import { join } from 'node:path';
import { setTimeout as sleep } from 'node:timers/promises';

export const repo = process.env.SOCIALHUB_GITHUB_REPO ?? 'glowingkitty/socialhub';
export const home = homedir();
export const mainCheckout = process.env.SOCIALHUB_MAIN_CHECKOUT ?? join(home, 'projects/socialhub');
export const state = process.env.SOCIALHUB_CI_STATE ?? join(mainCheckout, '.local/ci');
export const tier1 = 'socialhub/tier-1';
export const promotion = 'socialhub/promotion';
export const log = (message) => console.log(`CI ${message}`);
export const git = (...args) => execFileSync('git', args, { encoding: 'utf8', maxBuffer: 256 * 1024 * 1024 }).trim();
export const sha = (ref) => git('rev-parse', '--verify', `${ref}^{commit}`);
export const isSha = (value) => /^[0-9a-f]{40}$/.test(value);
export const fetchBranches = () => git('fetch', '--quiet', 'origin', 'main', 'dev');
export function ancestor(base, tip) {
  try {
    git('merge-base', '--is-ancestor', base, tip);
    return true;
  } catch (error) {
    if (error.status !== 1) throw error;
    return false;
  }
}
export function gh(path, data) {
  const args = ['api', '-H', 'X-GitHub-Api-Version: 2026-03-10', `repos/${repo}/${path}`];
  if (data) args.push('--method', 'POST', '--input', '-');
  const output = execFileSync('gh', args, { encoding: 'utf8', input: data && JSON.stringify(data), timeout: 60_000 });
  return output ? JSON.parse(output) : null;
}
export async function dispatch(workflow, ref, inputs, title) {
  const endpoint = `actions/workflows/${workflow}`;
  const response = gh(`${endpoint}/dispatches`, { ref, inputs });
  if (response?.workflow_run_id) return response.workflow_run_id;
  // Older API responses are empty. Use the unique run title rather than the newest run.
  for (let attempt = 0; attempt < 12; attempt++) {
    await sleep(5000);
    const match = gh(`${endpoint}/runs?event=workflow_dispatch&per_page=50`).workflow_runs.find((run) => run.display_title === title);
    if (match) return match.id;
  }
  throw new Error(`Could not locate ${title}`);
}
export async function watch(id, title, minutes) {
  const deadline = Date.now() + minutes * 60_000;
  let run;
  while (Date.now() < deadline) {
    try {
      run = gh(`actions/runs/${id}`);
    } catch (error) {
      log(`GitHub run ${id} is temporarily unavailable (${error.status ?? error.code})`);
      await sleep(20_000);
      continue;
    }
    if (run.status === 'completed') {
      if (run.display_title !== title || run.event !== 'workflow_dispatch') {
        throw new Error(`Unexpected GitHub run ${id}: ${run.event} ${run.display_title}`);
      }
      return run;
    }
    await sleep(12_000);
  }
  gh(`actions/runs/${id}/cancel`, {});
  throw new Error(`Timed out waiting for ${run?.html_url ?? id}`);
}
export function status(revision, context, state, description, url) {
  gh(`statuses/${revision}`, { state, context, description, ...(url ? { target_url: url } : {}) });
}
export function checkStatus(revision, context) {
  return gh(`commits/${revision}/status`).statuses.find((entry) => entry.context === context)?.state;
}
export function processResult(command, args, options = {}) {
  const child = spawn(command, args, { stdio: 'inherit', ...options });
  return new Promise((resolve, reject) => {
    child.once('error', reject);
    child.once('exit', (code) => resolve(code ?? 1));
  });
}
export function lockedGit(lock, ...args) {
  execFileSync('flock', [lock, 'git', ...args], { stdio: 'inherit' });
}
export function waiter(action, chat, key, args) {
  const script = join(home, 'projects/OpenMates/scripts/claude_chat_waiters.py');
  execFileSync('python3', [script, action, '--chat', chat, '--key', key, ...args], { stdio: 'inherit', timeout: 20_000 });
}
/** Like processResult, and also returns what the command printed. */
export function processOutput(command, args) {
  const child = spawn(command, args, { stdio: ['ignore', 'pipe', 'pipe'] });
  let text = '';
  const keep = (stream, out) => stream.on('data', (chunk) => { out.write(chunk); text += chunk; });
  keep(child.stdout, process.stdout);
  keep(child.stderr, process.stderr);
  return new Promise((resolve) => {
    child.once('error', () => resolve({ code: 1, text }));
    child.once('exit', (code) => resolve({ code: code ?? 1, text }));
  });
}
