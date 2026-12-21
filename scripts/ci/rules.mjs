import { execFileSync } from 'node:child_process';
import { gh, promotion, repo, tier1 } from './github.mjs';

const apply = process.argv.includes('--apply');
const existing = gh('rulesets?includes_parents=false&per_page=100');
for (const [branch, contexts] of [['dev', [tier1]], ['main', [tier1, promotion]]]) {
  const name = `SocialHub CI: ${branch}`;
  const rule = {
    name, target: 'branch', enforcement: 'active', bypass_actors: [],
    conditions: { ref_name: { include: [`refs/heads/${branch}`], exclude: [] } },
    rules: [
      { type: 'deletion' },
      { type: 'non_fast_forward' },
      { type: 'required_status_checks', parameters: {
        strict_required_status_checks_policy: false,
        required_status_checks: contexts.map((context) => ({ context })),
      } },
    ],
  };
  if (!apply) console.log(JSON.stringify(rule));
  else {
    const current = existing.find((entry) => entry.name === name);
    const path = `repos/${repo}/rulesets${current ? `/${current.id}` : ''}`;
    const result = JSON.parse(execFileSync('gh', ['api', '--method', current ? 'PUT' : 'POST', path, '--input', '-'],
      { input: JSON.stringify(rule), encoding: 'utf8' }));
    if (result.enforcement !== 'active') throw new Error(`${name} was not activated`);
    console.log(`${name} active (${result.id})`);
  }
}
