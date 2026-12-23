/**
 * Run `task` every `everyMs` until stopped, or `times` times when given; skipped while `when`
 * returns false. Used for the quick peer-card syncs around a QR scan (privacy PA-4: the profile
 * key comes in the owner's first card, not in the QR). Returns a stop function.
 */
export function repeat(task: () => void, everyMs: number, options: { times?: number; when?: () => boolean } = {}): () => void {
  let left = options.times ?? Infinity;
  const tick = setInterval(() => {
    if (options.when && !options.when()) return;
    task();
    if (--left <= 0) clearInterval(tick);
  }, everyMs);
  return () => clearInterval(tick);
}
