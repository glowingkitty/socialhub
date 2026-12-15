import { measureChatOpen } from "../fixtures/chat-open-metrics";
import { expect, test, type Browser, type Page } from "@playwright/test";
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import path from "node:path";

// Source fixture uses only new synthetic keys and refuses network. No production account or
// existing local browser profile is used. The output supplies a single disposable context.
type Fixture = { account: string; peer: string; chat: string; master: string;
  record: { v: number; pages?: unknown[]; detached_pages?: boolean } };

async function rendererMiB(browser: Browser) {
  const debuggerSession = await browser.newBrowserCDPSession();
  try {
    const { processInfo } = await debuggerSession.send("SystemInfo.getProcessInfo");
    let kib = 0;
    for (const process of processInfo.filter(p => p.type === "renderer")) {
      const maps = readFileSync(`/proc/${process.id}/smaps_rollup`, "utf8");
      kib += Number(/^Pss:\s+(\d+)/m.exec(maps)![1]);
    }
    return kib / 1024;
  } finally { await debuggerSession.detach(); }
}

test.use({ trace: "off", video: "on", reducedMotion: "no-preference" });
test.skip(process.env.SH_CHAT_ENCRYPTED !== "1", "Requires the production WASM build and synthetic journal generator");

async function seedEncryptedChat(page: Page, readThrough?: number) {
  const apiUrl = process.env.SH_CHAT_FIXTURE_API ?? "http://localhost:8017";
  const bytes = execFileSync(path.resolve("../target/debug/examples/long_chat_journal"), [apiUrl], { maxBuffer: 48 * 1024 * 1024 });
  const fixture = JSON.parse(bytes.toString()) as Fixture;
  await page.context().route(apiUrl.replace(/\/$/, "") + "/**", route => route.abort("internetdisconnected"));
  await page.route("**/__seed_chat_device__", route => route.fulfill({ contentType: "text/html", body: "<title>Preparing synthetic device</title>" }));
  await page.goto("/__seed_chat_device__");
  await page.evaluate(async ({ account, chat, peer, record, master, readThrough }) => {
    if ((await indexedDB.databases()).length) throw new Error("The synthetic device requires a fresh context");
    const open = (name: string, version: number, stores: string[]) => new Promise<IDBDatabase>((resolve, reject) => {
      const request = indexedDB.open(name, version);
      request.onupgradeneeded = () => stores.forEach(store => request.result.createObjectStore(store));
      request.onsuccess = () => resolve(request.result);
      request.onerror = () => reject(request.error);
    });
    const commit = (tx: IDBTransaction) => new Promise<void>((resolve, reject) => {
      tx.oncomplete = () => resolve();
      tx.onerror = tx.onabort = () => reject(tx.error);
    });
    const encoder = new TextEncoder();
    const key = () => crypto.subtle.generateKey({ name: "AES-GCM", length: 256 }, false, ["encrypt", "decrypt"]);
    const seal = async (key: CryptoKey, label: string, bytes: Uint8Array<ArrayBuffer>) => {
      const iv = crypto.getRandomValues(new Uint8Array(12));
      const data = await crypto.subtle.encrypt({ name: "AES-GCM", iv, additionalData: encoder.encode(label) }, key, bytes);
      return { iv, data };
    };
    const device = await key();
    const wrapped = await seal(device, "socialhub-master-v1", Uint8Array.from(atob(master), c => c.charCodeAt(0)));
    const b64 = (bytes: Uint8Array) => btoa(String.fromCharCode(...bytes));
    const paged = record.v === 3;
    const db = await open("socialhub-device-v1", paged ? 2 : 1, paged ? ["keys", "journal", "pages"] : ["keys", "journal"]);
    const tx = db.transaction(["keys", "journal"], "readwrite");
    tx.objectStore("keys").put(device, "device");
    tx.objectStore("keys").put({ iv: b64(wrapped.iv), sealed: b64(new Uint8Array(wrapped.data)) }, "master");
    tx.objectStore("keys").put(crypto.randomUUID(), "chat-page-revision");
    if (paged) {
      record.pages!.forEach((cipher, slot) => tx.objectStore("journal").put(cipher, slot));
      delete record.pages;
      record.detached_pages = true;
    }
    tx.objectStore("journal").put(JSON.stringify(record), "record");
    await commit(tx);
    db.close();

    const listKey = await key();
    const partner = `acct:${peer}`;
    const list = { v: 2, savedAt: new Date().toISOString(), account,
      chats: [{ id: chat, title: "Benchmark friend", personIds: [partner], messages: [], unread: readThrough === undefined ? 0 : 2, deviceReadThrough: readThrough }],
      people: [{ id: partner, name: "Benchmark friend", handle: "fixturefriend" }] };
    const snapshot = await seal(listKey, "socialhub-chat-list:2", encoder.encode(JSON.stringify(list)));
    const listDb = await open("socialhub-chat-list-v1", 1, ["keys", "lists"]);
    const save = listDb.transaction(["keys", "lists"], "readwrite");
    save.objectStore("keys").put(listKey, "list");
    save.objectStore("lists").put(snapshot, "current");
    await commit(save);
    listDb.close();
  }, { ...fixture, readThrough });
  await page.goto("/#chats");
}

async function dismissNotificationPrompt(page: Page) {
  const later = page.getByRole("button", { name: "Not now", exact: true }).first();
  if (await later.isVisible()) await later.click();
}

test("opens a 10k mixed encrypted device journal with the API offline", async ({ page, browser }, info) => {
  test.setTimeout(180_000);
  const coreWasmRequests: string[] = [];
  page.context().on("request", request => {
    if (/\/socialhub_web_core_bg[^/]*\.wasm$/.test(new URL(request.url()).pathname)) coreWasmRequests.push(request.url());
  });
  await seedEncryptedChat(page);
  const opener = page.getByRole("button", { name: /^Open conversation with Benchmark friend/ }).first();
  await expect(opener).toBeVisible({ timeout: 45_000 });
  await expect(page.locator("html[data-signed-in]")).toHaveCount(1, { timeout: 45_000 });
  expect(await page.evaluate(() => performance.getEntriesByName("socialhub:chat-page:device").length)).toBe(0);
  const memoryBefore = await rendererMiB(browser);
  const measured = await measureChatOpen(opener, true);
  const memoryOpen = await rendererMiB(browser);
  console.log("10k encrypted journal", JSON.stringify({ ...measured, rendererPssBeforeMiB: memoryBefore,
    rendererPssOpenMiB: memoryOpen, rendererPssDeltaMiB: memoryOpen - memoryBefore }));
  // Capture the transcript after handling the first-visit notification prompt, as a user would.
  await dismissNotificationPrompt(page);
  await page.screenshot({ animations: "disabled", path: info.outputPath("encrypted-chat-bottom.png") });
  expect.soft(measured.visibleId).toBe("long-9999");
  expect(coreWasmRequests).toHaveLength(1);
  expect(measured.mountedRows).toBeLessThanOrEqual(64);
  expect.soft(measured.firstVisibleMs).toBeLessThan(200);
  await expect.poll(() => page.evaluate(() => performance.getEntriesByName("socialhub:chat-page:primed").length),
    { timeout: 30_000 }).toBeGreaterThan(0);
  // A fresh tab load discards presentation state and the reader worker's WASM handle.
  await page.goto("/#chats");
  await page.reload();
  await expect(opener).toBeVisible();
  await expect(page.locator("html[data-signed-in]")).toHaveCount(1, { timeout: 45_000 });
  const repeatBefore = await rendererMiB(browser);
  const warm = await measureChatOpen(opener);
  const repeatOpen = await rendererMiB(browser);
  expect(await page.evaluate(() => performance.getEntriesByName("socialhub:chat-page:sealed").length)).toBeGreaterThan(0);
  console.log("10k encrypted journal warmed", JSON.stringify({ ...warm, rendererPssBeforeMiB: repeatBefore,
    rendererPssOpenMiB: repeatOpen, rendererPssDeltaMiB: repeatOpen - repeatBefore }));
  await page.screenshot({ animations: "disabled", path: info.outputPath("encrypted-chat-warm.png") });
  expect(warm.firstVisibleMs).toBeLessThan(200);
});

test("an offline cached chat opens at an older unread message without a sync error toast", async ({ page }, info) => {
  await seedEncryptedChat(page, 225);
  const opener = page.getByRole("button", { name: /^Open conversation with Benchmark friend/ }).first();
  await expect(opener).toBeVisible();
  await opener.click();
  // The pane transition can retain a visual copy. Check the interactive transcript.
  const log = page.getByRole("log", { name: "Messages" });
  const divider = log.locator(".chat-unread-divider");
  const unread = log.locator('[data-message-id="long-225"]');
  await expect(divider).toBeInViewport({ ratio: 1 });
  await expect(unread).toBeInViewport({ ratio: 1 });
  // Background refresh runs every two seconds. A failed poll must leave the transcript readable.
  const failed = page.locator(".toast").filter({ hasText: /transport_failed|server can.t be reached/i });
  await expect(failed).toHaveCount(0);
  await page.waitForTimeout(2200);
  await expect(failed).toHaveCount(0);
  await dismissNotificationPrompt(page);
  await expect(divider).toBeInViewport({ ratio: 1 });
  await expect(unread).toBeInViewport({ ratio: 1 });
  await page.screenshot({ animations: "disabled", path: info.outputPath("encrypted-chat-unread.png") });
});
