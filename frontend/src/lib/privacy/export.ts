/**
 * "Export my data" (GDPR Art. 15 and 20): one ZIP built on this device with
 * - `export.json`: machine-readable, schema `socialhub.export` version 1 (docs/specs/privacy.md),
 * - `media/…`: the files as stored (local post media, contact photos, and for accounts the
 *   decrypted media of their posts),
 * - `index.html`: a readable overview that works offline,
 * - `README.txt`: what is inside and how to read it.
 * Guests: everything on this device. Accounts: the same plus what the server holds, decrypted
 * by the core where this device has the keys.
 */
// i18n-ignore-file: the archive's README.txt and index.html are an English data document like export.json; the on-screen progress labels use t().
import { t } from "#lib/i18n";
import { buildZip, type ZipEntry } from "./zip";
import { readDevice, type DeviceSnapshot } from "./device-data";
import { migrateStoredProfile, type StoredProfile } from "../local-profile";

export const EXPORT_SCHEMA = "socialhub.export";
export const EXPORT_VERSION = 1;

/** The server part, as the core returns it (`export_server`). */
export interface ServerExport {
  server: Record<string, unknown>;
  decrypted: {
    contacts: unknown[];
    peer_names: Record<string, string>;
    posts: { id: string; media?: { index: number; mime: string; size: number }[] | null; [key: string]: unknown }[];
    chats: Record<string, unknown[]>;
  };
  deleted_peers?: unknown;
}
export interface ServerSource {
  fetch(): Promise<ServerExport>;
  postMedia(post: string, index: number): Promise<Blob>;
  contactPhoto?(id: string): Promise<Blob | undefined>;
}
export interface ExportProgress {
  phase: "device" | "server" | "media" | "archive" | "done";
  /** 0…1 */
  fraction: number;
  label: string;
}

const EXT: Record<string, string> = { "image/jpeg": "jpg", "image/png": "png", "image/webp": "webp", "image/gif": "gif", "image/heic": "heic", "video/mp4": "mp4", "video/quicktime": "mov", "video/webm": "webm" };
const ext = (blob: Blob, fallback = "bin") => EXT[blob.type] ?? fallback;
const safe = (id: string) => id.replace(/[^a-zA-Z0-9_-]/g, "_").slice(0, 80);

const DEMO_KEY = "socialhub-ui-demo-v1";
const PREFERENCE_KEYS = ["socialhub-appearance", "socialhub-palette", "socialhub-demo-settings-v1", "socialhub-recent-emoji", "socialhub-people-view", "socialhub-video-muted"];

/** The JSON document and the files, before zipping (exported for tests). */
export async function collectExport(options: { device?: DeviceSnapshot; server?: ServerSource; now?: Date; onProgress?: (p: ExportProgress) => void } = {}) {
  const now = options.now ?? new Date();
  const progress = options.onProgress ?? (() => {});
  progress({ phase: "device", fraction: 0.02, label: t("privacy.progressDevice") });
  const device = options.device ?? (await readDevice());
  const files: ZipEntry[] = [];
  const fileIndex: { path: string; kind: string; of: string; mime: string; bytes: number }[] = [];
  const addFile = (path: string, blob: Blob, kind: string, of: string) => {
    files.push({ path, data: blob });
    fileIndex.push({ path, kind, of, mime: blob.type || "application/octet-stream", bytes: blob.size });
    return path;
  };

  const stored = device.localStorage;
  const demoState = (stored[DEMO_KEY] ?? null) as Record<string, unknown> | null;
  const localPosts = device.localPosts.map((record) => ({
    ...record.post,
    media: record.media.map((m, i) => ({
      kind: m.kind, width: m.width, height: m.height, duration: m.duration,
      file: addFile(`media/posts/${safe(record.post.id)}-${i + 1}.${ext(m.file, m.kind === "video" ? "mp4" : "jpg")}`, m.file, "post", record.post.id),
      thumbnail: addFile(`media/posts/${safe(record.post.id)}-${i + 1}-thumbnail.${ext(m.thumbnail, "jpg")}`, m.thumbnail, "post_thumbnail", record.post.id),
    })),
  }));
  const contactPhotos = Object.fromEntries(device.contactPhotos.map(([id, blob]) => [id, addFile(`media/contacts/${safe(id)}.${ext(blob, "jpg")}`, blob, "contact_photo", id)]));
  const settings = Object.fromEntries(PREFERENCE_KEYS.filter((k) => k in stored).map((k) => [k, stored[k]]));

  let server: ServerExport | null = null;
  if (options.server) {
    progress({ phase: "server", fraction: 0.1, label: t("privacy.progressServer") });
    server = await options.server.fetch();
    const withMedia = server.decrypted.posts.filter((p) => p.media?.length);
    const total = withMedia.reduce((n, p) => n + (p.media?.length ?? 0), 0);
    let done = 0;
    for (const post of withMedia) {
      const paths: string[] = [];
      for (const item of post.media ?? []) {
        progress({ phase: "media", fraction: 0.15 + 0.45 * (done / Math.max(total, 1)), label: t("privacy.progressMedia", { current: done + 1, total }) });
        const blob = await options.server.postMedia(post.id, item.index);
        const typed = blob.type ? blob : new Blob([blob], { type: item.mime });
        paths.push(addFile(`media/server-posts/${safe(post.id)}-${item.index + 1}.${ext(typed)}`, typed, "post", post.id));
        done++;
      }
      post.media_files = paths;
    }
    if (options.server.contactPhoto) {
      for (const contact of server.decrypted.contacts as { id?: string; photo?: { object_id?: string } | null }[]) {
        if (!contact.id || !contact.photo) continue;
        const blob = await options.server.contactPhoto(contact.id).catch(() => undefined);
        if (blob) (contact as Record<string, unknown>).photo_file = addFile(`media/contacts/${safe(contact.id)}.${ext(blob, "jpg")}`, blob, "contact_photo", contact.id);
      }
    }
  }

  const document = {
    schema: EXPORT_SCHEMA,
    version: EXPORT_VERSION,
    generated_at: now.toISOString(),
    kind: server ? ((server.server.identity as { kind?: string } | undefined)?.kind ?? "account") : "guest",
    device: {
      profile: { local_name: migrateStoredProfile(stored["socialhub-local-profile"] as StoredProfile | null).name || null, local_username: (stored["socialhub-local-profile"] as StoredProfile | undefined)?.username ?? null, me: demoState?.me ?? null },
      consent: stored["socialhub-consent"] ?? null,
      contacts: (demoState?.contacts as unknown[] | undefined) ?? [],
      contact_photos: contactPhotos,
      chats: (demoState?.conversations as unknown[] | undefined) ?? [],
      posts: localPosts,
      events: (demoState?.events as unknown[] | undefined) ?? [],
      spaces: (demoState?.spaces as unknown[] | undefined) ?? [],
      settings,
      encrypted_device_journal: device.hasDeviceJournal ? "present; its contents are in 'server.decrypted'" : "absent",
      storage: { localStorage: stored, sessionStorage: device.sessionStorage },
    },
    server: server ?? null,
    files: fileIndex,
  };
  return { document, files };
}

/** Build the whole archive. */
export async function buildExport(options: Parameters<typeof collectExport>[0] = {}): Promise<{ blob: Blob; name: string; document: Awaited<ReturnType<typeof collectExport>>["document"] }> {
  const progress = options.onProgress ?? (() => {});
  const { document, files } = await collectExport(options);
  const now = options.now ?? new Date();
  const entries: ZipEntry[] = [
    { path: "export.json", data: JSON.stringify(document, null, 2) },
    { path: "index.html", data: renderIndex(document) },
    { path: "README.txt", data: README },
    ...files,
  ];
  const blob = await buildZip(entries, (done, total) => progress({ phase: "archive", fraction: 0.6 + 0.4 * (done / Math.max(total, 1)), label: t("privacy.progressArchive") }), now);
  progress({ phase: "done", fraction: 1, label: t("privacy.progressReady") });
  return { blob, name: `socialhub-export-${now.toISOString().slice(0, 10)}.zip`, document };
}

// The archive's README and index.html stay English, like export.json (a data document, not UI).
const README = `SocialHub data export
=====================

export.json   Everything in machine-readable JSON. Schema "socialhub.export", version 1,
              documented in docs/specs/privacy.md of the SocialHub source code.
index.html    A readable overview. Open it in any browser; it works offline.
media/        Your posts' photos and videos (full stored size, as everyone sees them; we
              keep no originals) and contact photos.

"device" is what this device stored. "server" (accounts and online guests) is what our server
holds for you; end-to-end encrypted parts were decrypted on your device ("server.decrypted").
"server.metadata_kept" lists the metadata the server sees or keeps.
Messages you sent stay on the devices of the people who received them; they are not part of
this export.
`;

const esc = (value: unknown) => String(value ?? "").replace(/[&<>"]/g, (c) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;" })[c]!);
const count = (value: unknown) => (Array.isArray(value) ? value.length : value && typeof value === "object" ? Object.keys(value).length : 0);

/** Readable overview (no scripts, no external resources). */
export function renderIndex(doc: Awaited<ReturnType<typeof collectExport>>["document"]): string {
  const device = doc.device;
  const server = doc.server?.server as Record<string, unknown> | undefined;
  const decrypted = doc.server?.decrypted;
  const rows: [string, number][] = [
    ["Contacts on this device", count(device.contacts)],
    ["Chats on this device", count(device.chats)],
    ["Posts made on this device", count(device.posts)],
    ["Contact photos", count(device.contact_photos)],
    ["Files in this archive", doc.files.length],
  ];
  if (server) {
    rows.push(["Contacts (synced, decrypted)", count(decrypted?.contacts)], ["Your posts on the server", count(server.posts)], ["Connections", count(server.connections)],
      ["Connection requests", count(server.connection_requests)], ["Following", count(server.following)], ["Likes", count(server.likes)], ["Events", count(server.events)],
      ["Spaces", count(server.spaces)], ["Reports you filed", count(server.reports_filed)], ["Reports about you", count(server.reports_about_you)],
      ["Login sessions", count(server.sessions)], ["Devices", count(server.devices)]);
  }
  const contacts = [...(device.contacts as { name?: string; notes?: string }[]), ...((decrypted?.contacts ?? []) as { name?: string; notes?: string }[])];
  const media = doc.files.filter((f) => f.mime.startsWith("image/"));
  const identity = server?.identity as { username?: string; email?: string; kind?: string } | undefined;
  return `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Your SocialHub data</title><style>body{font:16px/1.5 system-ui,sans-serif;margin:0 auto;max-width:860px;padding:24px;color:#1b1b1f;background:#fff}
@media (prefers-color-scheme:dark){body{background:#121216;color:#ececf1}td,th{border-color:#333}}h1{font-size:1.6rem}table{border-collapse:collapse;width:100%}td,th{border-bottom:1px solid #ddd;padding:6px 4px;text-align:left}
.grid{display:flex;flex-wrap:wrap;gap:8px}.grid img{width:120px;height:120px;object-fit:cover;border-radius:8px}</style></head><body>
<h1>Your SocialHub data</h1>
<p>Exported ${esc(doc.generated_at)} · ${esc(doc.kind === "guest" ? "Guest (this device only)" : "Account")}${identity?.username ? ` · @${esc(identity.username)}` : ""}${identity?.email ? ` · ${esc(identity.email)}` : ""}</p>
<p>The complete data is in <code>export.json</code> (schema ${esc(doc.schema)} v${doc.version}). Files are in <code>media/</code>.</p>
<h2>Overview</h2><table>${rows.map(([label, n]) => `<tr><th scope="row">${esc(label)}</th><td>${n}</td></tr>`).join("")}</table>
<h2>Consent</h2><p>${device.consent ? `Accepted ${esc((device.consent as { acceptedAt?: string }).acceptedAt)} (Terms ${esc((device.consent as { terms?: string }).terms)}, Privacy ${esc((device.consent as { privacy?: string }).privacy)})` : "No consent record on this device."}</p>
<h2>Contacts</h2>${contacts.length ? `<ul>${contacts.map((c) => `<li>${esc(c.name)}${c.notes ? ` — ${esc(c.notes)}` : ""}</li>`).join("")}</ul>` : "<p>None.</p>"}
<h2>Photos and videos</h2>${media.length ? `<div class="grid">${media.map((f) => `<a href="${esc(f.path)}"><img src="${esc(f.path)}" alt="${esc(f.kind)}"></a>`).join("")}</div>` : "<p>None.</p>"}
${server ? `<h2>What our server keeps about you</h2><ul>${((server.metadata_kept as string[]) ?? []).map((m) => `<li>${esc(m)}</li>`).join("")}</ul>` : ""}
<p>Messages you sent stay on the devices of the people who received them.</p></body></html>`;
}
