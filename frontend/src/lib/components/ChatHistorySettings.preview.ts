import { demoHistory } from "../demo-history";
import type { HistoryBackend } from "../backend/types";

const persisted = { persisted: async () => true, persist: async () => true };
const evictable = { persisted: async () => false, persist: async () => true };
const backedUp: HistoryBackend = {
  ...demoHistory,
  status: async () => ({ cloud: { at: Date.now() - 86_400_000, bytes: 1_840_000 }, cloudOn: true, localAt: Date.now() - 3 * 86_400_000, hasKey: true, limit: 100_000_000 }),
  transferRequests: async () => [],
};
const withMedia: HistoryBackend = {
  ...backedUp,
  status: async () => ({ cloud: { at: Date.now() - 86_400_000, bytes: 185_840_000, media: { count: 12, bytes: 184_000_000 } }, cloudOn: true,
    localAt: Date.now() - 3 * 86_400_000, hasKey: true, limit: 100_000_000, withMedia: true, mediaLimit: 1_000_000_000 }),
};
export default { history: demoHistory, storage: evictable };
export const variants = {
  "backed-up": { history: backedUp, storage: persisted },
  "with-media": { history: withMedia, storage: persisted },
  guest: { history: undefined, storage: persisted },
};
