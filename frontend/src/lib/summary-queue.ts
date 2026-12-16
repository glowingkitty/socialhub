// The one serial queue of on-device summaries (Apple: SocialHubKit `SummaryQueue`). One job runs at a
// time. Order: what the reader asked for, then the open chat newest first, then other chats newest
// first. A cancelled message is remembered and never starts by itself.

export type SummaryJob = { key: string; chat: string; sentAt: number; manual: boolean };
export type SummaryWork = (signal: AbortSignal) => Promise<void>;
type Entry = SummaryJob & { order: number; work: SummaryWork };

export class SummaryQueue {
  openChat: string | undefined;
  private pending = new Map<string, Entry>();
  private running: { entry: Entry; controller: AbortController } | undefined;
  private scheduled = false;
  private order = 0;
  private cancelled: Set<string>;

  constructor(cancelled: string[] = [], private remember: (keys: string[]) => void = () => {}) {
    this.cancelled = new Set(cancelled);
  }

  has(key: string) { return this.pending.has(key) || this.running?.entry.key === key; }
  wasCancelled(key: string) { return this.cancelled.has(key); }

  /**
   * False when the job is not taken: cancelled earlier, or already queued or running. A manual job
   * clears the memory of a cancel and stops a running automatic one, which waits its turn again.
   */
  submit(job: SummaryJob, work: SummaryWork): boolean {
    if (job.manual) {
      if (this.cancelled.delete(job.key)) this.remember([...this.cancelled]);
    } else if (this.cancelled.has(job.key) || this.has(job.key)) {
      return false;
    }
    this.pending.set(job.key, { ...job, order: ++this.order, work });
    if (job.manual && this.running && !this.running.entry.manual) this.requeue();
    this.schedule();
    return true;
  }

  cancel(key: string) {
    this.cancelled.add(key);
    this.remember([...this.cancelled]);
    this.drop(key);
  }

  /** Stops a job without remembering it (the model was turned off). */
  drop(key: string) {
    this.pending.delete(key);
    if (this.running?.entry.key === key) this.running.controller.abort();
  }

  keys(): string[] {
    return [...this.pending.keys(), ...(this.running ? [this.running.entry.key] : [])];
  }

  private requeue() {
    const { entry, controller } = this.running!;
    if (!this.pending.has(entry.key)) this.pending.set(entry.key, entry);
    controller.abort();
  }

  private next(): Entry | undefined {
    const open = (entry: Entry) => Number(entry.chat === this.openChat);
    return [...this.pending.values()].sort((a, b) => Number(b.manual) - Number(a.manual)
      || (a.manual ? a.order - b.order : open(b) - open(a) || b.sentAt - a.sentAt || a.order - b.order))[0];
  }

  /** Picks on the next turn, so everything queued together is ordered before the first starts. */
  private schedule() {
    if (this.scheduled) return;
    this.scheduled = true;
    queueMicrotask(() => { this.scheduled = false; void this.pump(); });
  }

  private async pump() {
    const entry = !this.running && this.next();
    if (!entry) return;
    this.pending.delete(entry.key);
    const controller = new AbortController();
    this.running = { entry, controller };
    try {
      await entry.work(controller.signal);
    } finally {
      // The next job starts only once this one has really returned.
      this.running = undefined;
      this.schedule();
    }
  }
}
