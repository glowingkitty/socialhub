// Single web fixes go live from main; dev gets them back with the next candidate, by itself (Marco, 2 Jan 2027, receipt
// caa7e1bf21341463: main being ahead of dev must not block anyone). `git`: runs git in the candidate's own checkout and returns its output.

/**
 * Merges main into the checked-out candidate if main holds only web fixes dev lacks. A conflict changes nothing and never blocks:
 * the candidate lands without main, and the files are named. -> 'contained' | 'merged' | 'other' | 'dirty' | { conflict: [files] }
 */
export function bringWebFixes({ git, main, onlyWebFixes }) {
  const ok = (...args) => { try { git(...args); return true; } catch { return false; } };
  if (ok('merge-base', '--is-ancestor', main, 'HEAD')) return 'contained';
  if (!onlyWebFixes) return 'other';
  if (git('status', '--porcelain', '--untracked-files=no')) return 'dirty';
  if (ok('merge', '--quiet', '--no-ff', '-m', 'Merge the web fixes that are live on main\n\nTest-Impact: none - each fix brought its own test', main)) return 'merged';
  const conflict = git('diff', '--name-only', '--diff-filter=U').split('\n').filter(Boolean);
  ok('merge', '--abort');
  return { conflict };
}
