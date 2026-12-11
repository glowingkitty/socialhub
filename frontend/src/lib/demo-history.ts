/**
 * Chat history in the fixture demo (docs/specs/chat-history.md): backups, restores and new-device
 * transfers that only change this page's state. The demo "backup file" is a small JSON stand-in
 * that names its key's fingerprint; nothing is encrypted or sent here. The real build does all of
 * it in the shared Rust core (`chat_backup.rs`, `chat_history.rs`).
 * Apple counterpart: HistoryCopy.demo in apple/SocialHubKit/Sources/SocialHubKit/LiveHistory.swift.
 */
import type { HistoryBackend, HistoryBackupStatus, HistoryTransferRequest, OwnHistoryTransfer } from "./backend/types";

const MINUTE = 60_000;
const DEMO_MESSAGES = 128;
const state = {
  key: null as string | null,
  exportAt: null as number | null,
  localAt: null as number | null,
  cloud: null as { at: number; bytes: number; media?: { count: number; bytes: number } } | null,
  cloudOn: false,
  withMedia: false,
  requests: null as HistoryTransferRequest[] | null,
  own: { status: "none" } as OwnHistoryTransfer,
  polls: 0,
};

/** A fresh 256-bit key in the same shape as the core's (43 characters, base64url). */
function newKey() {
  const bytes = crypto.getRandomValues(new Uint8Array(32));
  return btoa(String.fromCharCode(...bytes)).replace(/\+/g, "-").replace(/\//g, "_").replace(/=+$/, "");
}
async function fingerprint(key: string) {
  const digest = new Uint8Array(await crypto.subtle.digest("SHA-256", new TextEncoder().encode(key)));
  return Array.from(digest.slice(0, 8), (b) => b.toString(16).padStart(2, "0")).join("");
}
const status = (): HistoryBackupStatus => ({
  cloud: state.cloud, cloudOn: state.cloudOn, localAt: state.localAt, hasKey: !!state.key, limit: 100_000_000,
  withMedia: state.withMedia, mediaLimit: 1_000_000_000,
});
const sampleRequests = (): HistoryTransferRequest[] => [
  { id: "demo-transfer-ipad", platform: "ipad", code: "482 913", createdAt: Date.now() - 2 * MINUTE },
];

export const demoHistory: HistoryBackend = {
  async status() {
    return status();
  },
  async recoveryKey(create) {
    if (state.key) return { key: state.key, created: false };
    if (!create) throw new Error("no_backup_key");
    state.key = newKey();
    return { key: state.key, created: true };
  },
  async backupFile() {
    if (!state.key) throw new Error("no_backup_key");
    state.exportAt = Date.now();
    const file = { socialhub_demo_backup: 1, key: await fingerprint(state.key), messages: DEMO_MESSAGES, created_at: state.exportAt };
    return new Blob([JSON.stringify(file)], { type: "application/octet-stream" });
  },
  async backupSaved() {
    if (!state.exportAt) throw new Error("no_backup_file");
    state.localAt = state.exportAt;
    return status();
  },
  async cloudUpload(withMedia) {
    if (!state.key) throw new Error("no_backup_key");
    state.withMedia = withMedia ?? state.withMedia;
    // The demo's phone has added 12 photos and files.
    const media = state.withMedia ? { count: 12, bytes: 184_000_000 } : undefined;
    state.cloud = { at: Date.now(), bytes: 1_840_000 + (media?.bytes ?? 0), media };
    state.cloudOn = true;
    return status();
  },
  async cloudOff() {
    state.cloud = null;
    state.cloudOn = false;
    state.withMedia = false;
    return status();
  },
  async restoreFile(file, key) {
    let parsed: { socialhub_demo_backup?: number; key?: string; messages?: number };
    try {
      parsed = JSON.parse(await file.text());
    } catch {
      throw new Error("invalid_chat_backup");
    }
    if (parsed.socialhub_demo_backup !== 1) throw new Error("invalid_chat_backup");
    if (parsed.key !== (await fingerprint(key.trim()))) throw new Error("chat_backup_unlock_failed");
    state.key ??= key.trim();
    return parsed.messages ?? 0;
  },
  async restoreCloud(key) {
    if (!state.cloud) throw new Error("no_cloud_backup");
    if (key.trim() !== state.key) throw new Error("chat_backup_unlock_failed");
    return DEMO_MESSAGES;
  },
  async transferRequests() {
    state.requests ??= sampleRequests();
    return state.requests;
  },
  async approveTransfer(id) {
    state.requests = (state.requests ?? sampleRequests()).filter((request) => request.id !== id);
  },
  async declineTransfer(id) {
    state.requests = (state.requests ?? sampleRequests()).filter((request) => request.id !== id);
  },
  async requestTransfer() {
    if (state.own.status === "none" || state.own.status === "expired" || state.own.status === "declined") {
      state.own = { status: "requested", code: "305 771" };
      state.polls = 0;
    }
    return state.own;
  },
  async transferStatus() {
    // The demo's other device approves on the second look.
    if (state.own.status === "requested" && ++state.polls >= 2) state.own = { status: "complete", messages: DEMO_MESSAGES };
    return state.own;
  },
  async cancelTransfer() {
    state.own = { status: "none" };
  },
};

/** Tests and previews: start from a clean slate. */
export function resetDemoHistory() {
  Object.assign(state, { key: null, exportAt: null, localAt: null, cloud: null, cloudOn: false, withMedia: false, requests: null, own: { status: "none" }, polls: 0 });
}
