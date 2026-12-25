// i18n-ignore-file: preview fixture (channel names and Buffer messages are user/provider content)
/**
 * Preview and component-test stand-in for the core's Buffer operations (`CrosspostBackend`):
 * synthetic channels on example.org, no network. Any key of 8+ characters works except one
 * starting with "bad". The limit checks here are only a rough stand-in for the previews; the
 * real ones are in the shared core (`crosspost.rs`).
 */
import type { BufferChannel, BufferView, Crosspost, CrosspostBackend, CrosspostMode, CrosspostProblem } from "#lib/crosspost";

export const previewChannels: BufferChannel[] = [
  { id: "ch_mastodon", organization_id: "org_1", service: "mastodon", type: "profile", name: "Ada on Mastodon", handle: "ada@example.social", supported: true, max_characters: 500 },
  { id: "ch_bluesky", organization_id: "org_1", service: "bluesky", type: "profile", name: "ada.example.org", handle: "ada.example.org", supported: true },
  { id: "ch_instagram", organization_id: "org_1", service: "instagram", type: "business", name: "ada.makes", handle: "ada.makes", supported: true },
  { id: "ch_linkedin", organization_id: "org_1", service: "linkedin", type: "profile", name: "Ada Example", handle: "ada-example", supported: true },
  { id: "ch_pinterest", organization_id: "org_1", service: "pinterest", type: "profile", name: "Ada’s boards", handle: "adaboards", supported: false },
];

export const previewConnected: BufferView = {
  connected: true, key_hint: "7f3a", accounts: [{ id: "original", key_hint: "7f3a" }],
  channels: previewChannels.map((channel) => ({ ...channel, account_id: "original" })), defaults: ["ch_mastodon", "ch_bluesky"], mode: "now",
};

export const previewDirect: BufferView = {
  ...previewConnected,
  accounts: [
    ...previewConnected.accounts!,
    { id: "preview_discord", key_hint: "", provider: "discord", name: "Announcements" },
    { id: "preview_telegram", key_hint: "", provider: "telegram", name: "@market_news" },
  ],
  channels: [
    ...previewConnected.channels!,
    { id: "preview_discord", account_id: "preview_discord", organization_id: "preview_discord", service: "discord", name: "Announcements", supported: true },
    { id: "preview_telegram", account_id: "preview_telegram", organization_id: "preview_telegram", service: "telegram", name: "@market_news", supported: true },
  ],
};

export const previewMultiAccount: BufferView = {
  ...previewConnected,
  accounts: [...previewConnected.accounts!, { id: "studio", key_hint: "3c2b" }],
  channels: [
    ...previewConnected.channels!.map((channel) => ({ ...channel, account_hint: "7f3a" })),
    { ...previewChannels[0], id: "ch_studio", account_id: "studio", account_hint: "3c2b", name: "Ada’s studio" },
  ],
};

const LIMITS: Record<string, [string, number]> = { mastodon: ["Mastodon", 500], bluesky: ["Bluesky", 300], instagram: ["Instagram", 2196], linkedin: ["LinkedIn", 3000] };

export function previewApi(start: BufferView = { connected: false }, delay = 250): CrosspostBackend {
  let view: BufferView = structuredClone(start);
  const wait = <T,>(value: T) => new Promise<T>((resolve) => setTimeout(() => resolve(structuredClone(value)), delay));
  const fail = (code: string) => new Promise<never>((_, reject) => setTimeout(() => reject(new Error(code)), delay));
  const results = new Map<string, Crosspost[]>();
  return {
    get: () => wait(view),
    connect(key, provider = "buffer", target) {
      if (provider !== "buffer") {
        const name = provider === "discord" ? "Announcements" : target;
        if (!name || key.length < 8) return fail("422: crosspost_destination_invalid");
        const id = "preview_" + provider;
        const accounts = (view.accounts ?? []).filter((account) => account.id !== id);
        const channels = (view.channels ?? []).filter((channel) => channel.id !== id);
        return wait(view = { ...view, connected: true,
          accounts: [...accounts, { id, key_hint: "", provider, name }],
          channels: [...channels, { id, account_id: id, organization_id: id, service: provider, name, supported: true }],
        });
      }
      if (key.startsWith("bad") || key.length < 8) return fail("422: buffer_key_invalid");
      const key_hint = key.slice(-4);
      if (!view.connected) {
        return wait(view = { ...previewConnected, defaults: [], key_hint, accounts: [{ id: "original", key_hint }] });
      }
      const accounts = view.accounts ?? [];
      if (accounts.some((account) => account.key_hint === key_hint)) return wait(view);
      const id = "studio-" + key_hint;
      return wait(view = { ...view, accounts: [...accounts, { id, key_hint }], channels: [
        ...(view.channels ?? []).map((channel) => ({
          ...channel, account_hint: accounts.find((account) => account.id === channel.account_id)?.key_hint,
        })),
        { ...previewChannels[0], id, account_id: id, account_hint: key_hint, name: "Ada’s studio" },
      ] });
    },
    refresh: () => wait(view),
    choose: (choice) => wait(view = { ...view, ...(choice.defaults ? { defaults: choice.defaults } : {}), ...(choice.mode ? { mode: choice.mode } : {}) }),
    disconnect(id) {
      const accounts = (view.accounts ?? []).filter((account) => id && account.id !== id);
      if (!accounts.length) return wait(view = { connected: false });
      const channels = (view.channels ?? []).filter((channel) => channel.account_id !== id)
        .map((channel) => accounts.length === 1 ? { ...channel, account_hint: undefined } : channel);
      return wait(view = { ...view, accounts, channels, key_hint: accounts[0].key_hint,
        defaults: view.defaults?.filter((id) => channels.some((channel) => channel.id === id)) });
    },
    async check(channels, text, media) {
      const out: Record<string, CrosspostProblem[]> = {};
      for (const id of channels) {
        const channel = view.channels?.find((c) => c.id === id);
        const [name, max] = LIMITS[channel?.service ?? ""] ?? ["", Infinity];
        const problems: CrosspostProblem[] = [];
        if ([...text].length > max) problems.push({ level: "block", constraint: "text", text: `${name} allows ${max.toLocaleString("en")} characters; this post has ${[...text].length.toLocaleString("en")}.` });
        if (channel?.service === "instagram" && !media.length) problems.push({ level: "block", constraint: "needs_media", text: "Instagram needs a photo or video." });
        if (channel?.service === "mastodon" && media.length > 4) problems.push({ level: "block", text: "allows up to 4 photos", attachment: 4 });
        out[id] = problems;
      }
      return out;
    },
    send(postId: string, channels: string[], mode: CrosspostMode) {
      const rows: Crosspost[] = channels.map((id) => {
        const channel = view.channels?.find((c) => c.id === id);
        return { channel_id: id, service: channel?.service ?? "", label: channel?.name ?? id, mode, status: mode === "queue" ? "queued" : "sent", due_at: mode === "queue" ? "2026-12-06T09:00:00Z" : null };
      });
      results.set(postId, rows);
      // Component tests read what was sent (previews show no toasts).
      ((globalThis as { __crosspostSends?: unknown[] }).__crosspostSends ??= []).push({ postId, channels, mode });
      return wait({ crossposts: rows });
    },
    retry(postId, channels) {
      const rows = (results.get(postId) ?? previewResults).map((row) => channels.includes(row.channel_id) ? { ...row, status: "sent" as const, message: null } : row);
      results.set(postId, rows);
      return wait({ crossposts: rows });
    },
    resume: () => wait({ sent: [] }),
  };
}

/** A post's results with one failure, for the status preview. */
export const previewResults: Crosspost[] = [
  { channel_id: "ch_instagram", service: "instagram", label: "Instagram · @ada.makes", mode: "now", status: "sent", url: "https://example.test/instagram/post/1" },
  { channel_id: "ch_mastodon", service: "mastodon", label: "Mastodon · @ada@example.social", mode: "now", status: "sent", url: "https://example.test/mastodon/post/1" },
  { channel_id: "ch_bluesky", service: "bluesky", label: "Bluesky · ada.example.org", mode: "now", status: "sent", url: "https://example.test/bluesky/post/1" },
  { channel_id: "ch_bluesky_queued", service: "bluesky", label: "Bluesky · studio.example.org", mode: "queue", status: "queued", due_at: "2026-12-06T09:00:00Z" },
  { channel_id: "ch_linkedin", service: "linkedin", label: "LinkedIn · Ada Example", mode: "now", status: "failed", message: "LinkedIn posts cannot exceed 3000 characters." },
  { channel_id: "ch_threads", service: "threads", label: "Threads · @ada.example", mode: "now", status: "sending", checking: true, message: "Buffer took too long to answer." },
];
