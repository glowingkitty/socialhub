import { execFileSync } from 'node:child_process';
import { readFileSync } from 'node:fs';
import { basename } from 'node:path';

const git = (...args) => execFileSync('git', args, { encoding: 'utf8' });
const [base, head, platform] = process.argv.slice(2);
if (![base, head].every((sha) => /^[0-9a-f]{40}$/.test(sha))) throw new Error('Expected base and candidate SHAs');
if (git('rev-parse', 'HEAD').trim() !== head) throw new Error('Checkout differs from candidate');
const paths = (text) => text.split('\0').filter(Boolean);
const changed = paths(git('diff', '--name-only', '-z', '--no-renames', base, head));
const files = paths(git('ls-files', '-z'));
const words = (value) => value.replace(/([a-z])([A-Z])/g, '$1 $2').toLowerCase().split(/[^a-z0-9]+/)
  .filter((word) => word.length > 2 && !['tests', 'test', 'spec', 'view', 'views', 'model', 'screen', 'social', 'hub', 'swift'].includes(word))
  .map((word) => word.replace(/s$/, ''));
const relates = (file, sources) => {
  const name = basename(file).replace(/(UI)?Tests\.swift$|\.spec\.ts$/g, '');
  const features = words(name);
  return sources.some((source) => {
    const tokens = new Set(words(source));
    return features.length && features.every((token) => tokens.has(token));
  });
};

if (platform === 'web' || platform === 'real') {
  const directory = platform === 'real' ? 'real' : '(components|flows)';
  const browser = files.filter((p) => new RegExp(`^frontend/tests/${directory}/.*[.]spec[.]ts$`).test(p));
  const sources = changed.filter((p) => /^frontend\/src\//.test(p));
  const shared = changed.some((p) => /^frontend\/(?:[^/]+\.(?:json|yaml|ts)|src\/(?:main\.|lib\/(?:router\.|types\.|backend\/))|tests\/(?!components\/|flows\/|unit\/|real\/))/.test(p));
  const specs = browser.filter((p) => (platform === 'web' && shared) || changed.includes(p) || relates(p, sources));
  if (sources.length && specs.length === 0) specs.push(...browser.filter((p) => /\/hash-navigation\.spec\.ts$/.test(p)));
  for (const spec of specs) console.log(spec.replace(/^frontend\//, ''));
} else {
  const unit = platform === 'kit';
  const directory = { ios: 'SocialHubUITests', mac: 'SocialHubMacUITests', watch: 'SocialHubWatchUITests', kit: 'SocialHubKit/Tests/SocialHubKitTests' }[platform];
  if (!directory) throw new Error('Unknown platform');
  const sources = changed.filter((p) => p.startsWith('apple/') && p.includes('/Sources/'));
  const candidates = files.filter((p) => p.startsWith(`apple/${directory}/`) && p.endsWith('.swift'));
  const direct = candidates.filter((p) => changed.includes(p) || relates(p, sources));
  const shared = changed.some((p) => /^apple\/(?:project\.yml|CoreHeaders\/|SocialHub\/Sources\/(?:Shell|App)\/)|^crates\/socialhub-(?:apple|client)-core\//.test(p));
  const fallback = unit ? /\/(?:Chats|Models|PeopleProfile)Tests\.swift$/ : /\/(?:Shell|WideShellControls|WatchShell|WatchNavigation)(?:UI)?Tests\.swift$/;
  if (shared || (sources.length && direct.length === 0)) {
    const smoke = candidates.find((p) => fallback.test(p)) ?? candidates.find((p) => /Tests\.swift$/.test(p));
    if (smoke && !direct.includes(smoke)) direct.push(smoke);
  }
  for (const file of direct) {
    const code = readFileSync(file, 'utf8');
    for (const match of code.matchAll(/^\s*(?:(?:final|private)\s+)*(?:class|struct)\s+(\w*Tests)\b/gm)) console.log(match[1]);
  }
}
