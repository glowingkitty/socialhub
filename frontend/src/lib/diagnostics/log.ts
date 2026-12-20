
export const retentionOptions = [0, 15, 30, 60] as const;
export type Retention = typeof retentionOptions[number];
export type LogEntry = readonly [number, number, ...number[]];

const preference = "socialhub-diagnostics-retention";
const clearedAt = "socialhub-diagnostics-cleared";
export const DIAGNOSTICS_DB = "socialhub-diagnostics";
const maxEntries = 16_000; // Even at maximum field widths, the wire representation stays below 2 MiB.
const fieldCounts = [0, 4, 2, 1, 3, 1, 2, 4, 4, 3, 3, 2, 7, 3, 6, 3, 3, 4, 3];
const maxValue = 2 ** 48 - 1;

export const events = {
  environment: 1, network: 2, console: 3, request: 4, sync: 5, call: 6,
  rtc: 7, capacity: 8, webStorage: 9, indexedStore: 10, cache: 11,
  model: 12, content: 13, crash: 14, disk: 15, appleEnvironment: 16, build: 17,
  // [stage, ms, ms since launch]; stage 5: opening Share to the first QR frame (Apple StartupStage).
  startup: 18,
} as const;

// Reconstruct the tuple explicitly. No URLs, messages, exception strings or arbitrary objects enter storage.
export function redact(value: unknown): LogEntry | undefined {
  if (!Array.isArray(value)) return;
  const [time, kind, ...fields] = value;
  if (!Number.isSafeInteger(time) || time <= 0 || time > maxValue ||
      !Number.isInteger(kind) || kind <= 0 || fields.length !== fieldCounts[kind] ||
      !fields.every((field) => Number.isSafeInteger(field) && field >= 0 && field <= maxValue)) return;
  return [time, kind, ...fields];
}

export function retention(): Retention {
  try {
    const raw = localStorage.getItem(preference);
    const value = raw === null ? 30 : Number(raw);
    return retentionOptions.find((option) => option === value) ?? 30;
  } catch { return 30; }
}

let entries: LogEntry[] = [];
let pending: LogEntry[] = [];
let timer: ReturnType<typeof setTimeout> | undefined;
let connection: Promise<IDBDatabase> | undefined;
let writes = Promise.resolve();
let recordingEnabled = true;

function open() {
  return connection ??= new Promise<IDBDatabase>((resolve, reject) => {
    const request = indexedDB.open(DIAGNOSTICS_DB, 1);
    request.onupgradeneeded = () => {
      request.result.createObjectStore("events", { autoIncrement: true }).createIndex("time", "time");
    };
    request.onsuccess = () => {
      const db = request.result;
      db.onversionchange = () => {
        db.close();
        connection = undefined;
      };
      resolve(db);
    };
    request.onerror = () => reject(request.error);
  });
}

function cutoff() {
  const age = Date.now() - retention() * 60_000;
  try {
    const deleted = Number(localStorage.getItem(clearedAt) ?? 0);
    return Number.isSafeInteger(deleted) ? Math.max(age, deleted + 1) : age;
  }
  catch { return age; }
}

let environment: number[] = [];
let applicationBuild: number[] = [];
function recordEnvironment() {
  if (environment.length) record(events.environment, ...environment);
  if (applicationBuild.length) record(events.build, ...applicationBuild);
}

function persist(clear = false) {
  if (!recordingEnabled) return Promise.resolve();
  const keepAfter = cutoff();
  entries = entries.filter((entry) => entry[0] >= keepAfter);
  const batch = pending;
  pending = [];
  const operation = writes.then(async () => {
    if (!recordingEnabled) return;
    const db = await open();
    await new Promise<void>((resolve, reject) => {
      const tx = db.transaction("events", "readwrite");
      const store = tx.objectStore("events");
      if (clear || retention() === 0) store.clear();
      else {
        const keepAfter = cutoff();
        const expired = store.index("time").getAllKeys(IDBKeyRange.upperBound(keepAfter, true));
        expired.onsuccess = () => {
          for (const key of expired.result) store.delete(key);
          for (const entry of batch) if (entry[0] >= keepAfter) store.add({ time: entry[0], entry });
          const count = store.count();
          count.onsuccess = () => {
            let excess = count.result - maxEntries;
            if (excess <= 0) return;
            const oldest = store.index("time").openCursor();
            oldest.onsuccess = () => {
              const cursor = oldest.result;
              if (cursor && excess-- > 0) { cursor.delete(); cursor.continue(); }
            };
          };
        };
      }
      tx.oncomplete = () => resolve();
      tx.onabort = tx.onerror = () => reject(tx.error);
    });
  });
  writes = operation.catch(() => { connection = undefined; });
  return operation;
}

export function record(kind: number, ...values: number[]) {
  if (!recordingEnabled || retention() === 0) return;
  const entry = redact([Date.now(), kind, ...values]);
  if (!entry) return;
  entries.push(entry);
  pending.push(entry);
  if (entries.length > maxEntries) entries.splice(0, 128);
  if (pending.length > maxEntries) pending.splice(0, pending.length - maxEntries);
  if (timer === undefined) timer = setTimeout(() => { timer = undefined; void persist().catch(() => {}); }, 500);
}

/** Stop this page from writing diagnostics into a database being erased. */
export async function stopDiagnosticsForDeviceWipe() {
  recordingEnabled = false;
  clearTimeout(timer);
  timer = undefined;
  entries = [];
  pending = [];
  await writes;
  const db = await connection?.catch(() => undefined);
  db?.close();
  connection = undefined;
}

export async function deleteLogs() {
  entries = [];
  pending = [];
  try { localStorage.setItem(clearedAt, String(Date.now())); } catch { /* IndexedDB can still be cleared. */ }
  await persist(true);
}

export async function setRetention(value: Retention) {
  localStorage.setItem(preference, String(value));
  if (value === 0) await deleteLogs();
  else await persist();
}

export async function logs(): Promise<LogEntry[]> {
  if (!recordingEnabled || !retention()) return [];
  try {
    await persist();
    if (!recordingEnabled) return [];
    const db = await open();
    const saved = await new Promise<unknown[]>((resolve, reject) => {
      const request = db.transaction("events").objectStore("events").getAll();
      request.onsuccess = () => resolve(request.result);
      request.onerror = () => reject(request.error);
    });
    if (!recordingEnabled || !retention()) return [];
    const keepAfter = cutoff();
    return saved.map((row) => redact((row as { entry?: unknown } | null)?.entry)).filter((entry): entry is LogEntry => !!entry && entry[0] >= keepAfter);
  } catch {
    const keepAfter = cutoff();
    return entries.filter((entry) => entry[0] >= keepAfter);
  }
}

const routes = ["account", "auth", "calls", "chat", "contacts", "devices", "diagnostic-reports",
  "directory", "events", "feed", "groups", "login", "media", "notifications", "pairing",
  "passkeys", "people", "posts", "profile", "public", "records", "reminders", "reports", "spaces", "sync"];
export function requestFields(url: string, origin: string, status: number, milliseconds: number) {
  let endpoint = 0;
  try {
    const parsed = new URL(url, typeof location === "undefined" ? origin : location.href);
    if (parsed.origin !== origin || !/^https?:$/.test(parsed.protocol)) return;
    endpoint = routes.indexOf(parsed.pathname.replace(/^\/api(?=\/)/, "").split("/")[1]) + 1;
  } catch { return; }
  return [endpoint, status, Math.round(milliseconds)];
}

export function recordRTC(pair: RTCIceCandidatePairStats, candidate?: string) {
  record(events.rtc, Math.round((pair.currentRoundTripTime ?? 0) * 1000),
    pair.bytesSent ?? 0, pair.bytesReceived ?? 0, ["host", "srflx", "prflx", "relay"].indexOf(candidate ?? "") + 1);
}

export function valueBytes(value: unknown, seen = new WeakSet<object>()): number {
  if (typeof value === "string") return new TextEncoder().encode(value).length;
  if (typeof value === "number" || typeof value === "bigint" || value instanceof Date) return 8;
  if (typeof value === "boolean") return 1;
  if (!value || typeof value !== "object" || seen.has(value)) return 0;
  seen.add(value);
  if (value instanceof Blob) return value.size;
  if (value instanceof ArrayBuffer || ArrayBuffer.isView(value)) return value.byteLength;
  if (value instanceof Map) return [...value].reduce((sum, [key, val]) => sum + valueBytes(key, seen) + valueBytes(val, seen), 0);
  if (value instanceof Set) return [...value].reduce((sum, item) => sum + valueBytes(item, seen), 0);
  return Object.entries(value).reduce((sum, [key, val]) => sum + valueBytes(key) + valueBytes(val, seen), 0);
}

function storageTotals(storage: Storage): [number, number] {
  let bytes = 0;
  for (let i = 0; i < storage.length; i++) {
    const key = storage.key(i);
    if (key !== null) bytes += valueBytes(key) + valueBytes(storage.getItem(key));
  }
  return [storage.length, bytes];
}

export async function collectStorage() {
  if (!retention()) return;
  recordEnvironment();
  await Promise.allSettled([
    (async () => {
      const estimate = await navigator.storage?.estimate();
      record(events.capacity, estimate?.usage ?? 0, estimate?.quota ?? 0,
        Number(await navigator.storage?.persisted() ?? false), document.cookie.split(";").filter(Boolean).length);
    })(),
    (async () => { record(events.webStorage, 1, ...storageTotals(localStorage)); })(),
    (async () => { record(events.webStorage, 2, ...storageTotals(sessionStorage)); })(),
    (async () => {
      const names = await caches.keys();
      for (const [index, name] of names.entries()) {
        const cache = await caches.open(name);
        let bytes = 0;
        for (const key of await cache.keys()) {
          const response = await cache.match(key);
          const length = response?.headers.get("content-length");
          bytes += length && /^\d+$/.test(length) ? Number(length) : (await response?.blob())?.size ?? 0;
        }
        record(events.cache, index + 1, bytes);
      }
    })(),
    (async () => {
      const databases = await indexedDB.databases?.() ?? [];
      for (const [index, info] of databases.entries()) {
        if (!info.name || info.name === DIAGNOSTICS_DB) continue;
        const db = await new Promise<IDBDatabase>((resolve, reject) => {
          const request = indexedDB.open(info.name!, info.version);
          request.onupgradeneeded = () => request.transaction?.abort();
          request.onsuccess = () => resolve(request.result);
          request.onerror = () => reject(request.error);
          request.onblocked = () => reject(new Error("blocked"));
        }).catch(() => undefined);
        if (!db) continue;
        try {
          for (const [storeIndex, name] of [...db.objectStoreNames].entries()) {
            const counts = await new Promise<[number, number]>((resolve, reject) => {
              let count = 0;
              let bytes = 0;
              const request = db.transaction(name).objectStore(name).openCursor();
              request.onerror = () => reject(request.error);
              request.onsuccess = () => {
                const cursor = request.result;
                if (!cursor) { resolve([count, bytes]); return; }
                count++;
                bytes += valueBytes(cursor.key) + valueBytes(cursor.value);
                cursor.continue();
              };
            });
            record(events.indexedStore, (index + 1) * 65536 + storeIndex + 1, ...counts);
          }
        } finally { db.close(); }
      }
    })(),
  ]);
}

export function startDiagnostics(apiOrigin: string, version: string, build: string) {
  const connectivity = (navigator as Navigator & { connection?: EventTarget & { type?: string } }).connection;
  const online = () => record(events.network, navigator.onLine ? 1 : 0,
    ["wifi", "cellular", "ethernet", "bluetooth"].indexOf(connectivity?.type ?? "") + 1);
  connectivity?.addEventListener("change", online);
  addEventListener("online", online);
  addEventListener("offline", online);
  addEventListener("error", () => record(events.console, 3));
  addEventListener("unhandledrejection", () => record(events.console, 4));
  for (const [level, kind] of [["warn", 1], ["error", 2]] as const) {
    const original = console[level].bind(console);
    console[level] = (...args: unknown[]) => { record(events.console, kind); original(...args); };
  }
  window.addEventListener("storage", (event) => {
    if (event.key === preference && !retention()) { entries = []; pending = []; }
    if (event.key === clearedAt) {
      const keepAfter = cutoff();
      entries = entries.filter((entry) => entry[0] >= keepAfter);
      pending = pending.filter((entry) => entry[0] >= keepAfter);
    }
  });
  addEventListener("pagehide", () => { void persist().catch(() => {}); });
  setInterval(() => { if (retention()) void persist().catch(() => {}); }, 30_000);
  const agent = navigator.userAgent;
  const browser = /Edg\/(\d+)/.exec(agent) ?? /(?:Chrome|CriOS)\/(\d+)/.exec(agent) ??
    /(?:Firefox|FxiOS)\/(\d+)/.exec(agent) ?? /Version\/(\d+)/.exec(agent);
  const system = /(?:Windows NT|Android|OS|Mac OS X) (\d+)/.exec(agent);
  const family = /Edg\//.test(agent) ? 1 : /(?:Chrome|CriOS)\//.test(agent) ? 2 :
    /(?:Firefox|FxiOS)\//.test(agent) ? 3 : browser ? 4 : 0;
  const os = /Android/.test(agent) ? 1 : /iPhone|iPad/.test(agent) ? 2 : /Macintosh/.test(agent) ? 3 :
    /Windows/.test(agent) ? 4 : /Linux/.test(agent) ? 5 : 0;
  environment = [family, Number(browser?.[1] ?? 0), os, Number(system?.[1] ?? 0)];
  const [major, minor, patch] = version.split(".").map(Number);
  applicationBuild = [major, minor, patch, /^[0-9a-f]{12,}$/i.test(build) ? parseInt(build.slice(0, 12), 16) : 0];
  recordEnvironment();
  online();
  const fetchRequest = window.fetch.bind(window);
  window.fetch = async (input, init) => {
    if (!retention()) return fetchRequest(input, init);
    const started = performance.now();
    let status = 0;
    try {
      const response = await fetchRequest(input, init);
      status = response.status;
      return response;
    } finally {
      const address = input instanceof Request ? input.url : String(input);
      const fields = requestFields(address, apiOrigin, status, performance.now() - started);
      if (fields) record(events.request, ...fields);
    }
  };
}
