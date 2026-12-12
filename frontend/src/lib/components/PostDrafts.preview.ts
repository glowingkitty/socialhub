import type { DraftSummary } from "#lib/backend/types";

const now = Date.now();
const drafts: DraftSummary[] = [
  { id: "canal", revision: 3, text: "Picnic by the canal at noon, bring something to share", audience: "met", media: 2, audio: false, poll: false, updatedAt: now - 4 * 60_000 },
  { id: "names", revision: 1, text: "", audience: "public", media: 0, audio: false, poll: true, updatedAt: now - 3 * 3_600_000 },
  { id: "walk", revision: 2, text: "Morning walk notes\nThe river was quiet today.", audience: "close", media: 1, audio: true, poll: false, updatedAt: now - 2 * 86_400_000 },
];

export default {
  load: async () => drafts,
  synced: true,
  current: "canal",
  busy: false,
  canStartNew: true,
  onOpen: async () => {},
  onDelete: async () => {},
  onNew: async () => {},
  onClose: () => {},
};

export const variants = {
  local: { synced: false, current: undefined, canStartNew: false },
  empty: { load: async () => [] },
  uploading: { busy: true },
};
