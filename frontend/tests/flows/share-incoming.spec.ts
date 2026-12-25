import { expect, test, type Page } from "@playwright/test";
import { samplePdf } from "../../src/lib/components/ChatPdfViewer.preview";
import { plaintextAt } from "../at-rest";
import { openDrafts } from "../post-composer";
import { inNewLook } from "../refined";

/**
 * Sharing into SocialHub through the installed web app's share target
 * (docs/specs/share-extension.md). The service worker keeps the POSTed form sealed in IndexedDB
 * `socialhub-share-v2` (static/reminder-sw.js) and opens `/?share=<id>`; this spec seals a form
 * there the same way and checks nothing of it is readable before the app opens it.
 */
async function share(page: Page, fields: Record<string, string>, files: { name: string; type: string; base64: string }[] = [], free = false) {
  await page.goto(free ? "/?demo-plan=free#chats" : "/#chats");
  const id = await page.evaluate(async ({ fields, files }) => {
    const form = new FormData();
    for (const [name, value] of Object.entries(fields)) form.set(name, value);
    for (const file of files) {
      const bytes = Uint8Array.from(atob(file.base64), (c) => c.charCodeAt(0));
      form.append("files", new File([bytes], file.name, { type: file.type }));
    }
    const id = crypto.randomUUID();
    const body = new Response(form);
    const type = body.headers.get("content-type") || "";
    const plain = await body.arrayBuffer();
    const db = await new Promise<IDBDatabase>((resolve, reject) => {
      const open = indexedDB.open("socialhub-share-v2", 1);
      open.onupgradeneeded = () => { open.result.createObjectStore("keys"); open.result.createObjectStore("items"); };
      open.onsuccess = () => resolve(open.result);
      open.onerror = () => reject(open.error);
    });
    const tx = (store: string, run: (s: IDBObjectStore) => IDBRequest | void) => new Promise<unknown>((resolve, reject) => {
      const t = db.transaction(store, "readwrite");
      const request = run(t.objectStore(store));
      t.oncomplete = () => resolve(request?.result);
      t.onerror = () => reject(t.error);
    });
    let key = (await tx("keys", (s) => s.get("share"))) as CryptoKey | undefined;
    if (!key) {
      key = await crypto.subtle.generateKey({ name: "AES-GCM", length: 256 }, false, ["encrypt", "decrypt"]);
      await tx("keys", (s) => void s.put(key, "share"));
    }
    const aad = new TextEncoder().encode(`socialhub-share:${id}`);
    const iv = crypto.getRandomValues(new Uint8Array(12));
    const typeIv = crypto.getRandomValues(new Uint8Array(12));
    const data = await crypto.subtle.encrypt({ name: "AES-GCM", iv, additionalData: aad }, key, plain);
    const sealedType = await crypto.subtle.encrypt({ name: "AES-GCM", iv: typeIv, additionalData: aad }, key, new TextEncoder().encode(type));
    await tx("items", (s) => void s.put({ at: Date.now(), iv, data, typeIv, type: sealedType }, id));
    db.close();
    return id;
  }, { fields, files });
  for (const value of Object.values(fields)) expect(await plaintextAt(page, value)).toEqual([]);
  const url = new URL(page.url());
  url.searchParams.set("share", id);
  await page.goto(url.href);
  const sheet = page.getByRole("dialog", { name: "Share to SocialHub" });
  await expect(sheet).toBeVisible();
  await expect(page).not.toHaveURL(/share=/);
  return sheet;
}

// A generated 1×1 PNG (no external media).
const PIXEL = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==";

/** A microphone made of an oscillator, so headless browsers can record (as chat-files.spec.ts). */
async function fakeMicrophone(page: Page) {
  await page.addInitScript(() => {
    navigator.mediaDevices.getUserMedia = async () => {
      const ctx = new AudioContext();
      const osc = ctx.createOscillator();
      const dest = ctx.createMediaStreamDestination();
      osc.frequency.value = 220;
      osc.connect(dest);
      osc.start();
      return dest.stream;
    };
  });
}

test("a shared link goes to a chat found by search, with a message, and arrives with its card", async ({ page }) => {
  const sheet = await share(page, { title: "Balcony tomatoes", url: "https://example.org/balcony-tomatoes" });
  await expect(sheet.getByText("Balcony tomatoes")).toBeVisible();
  await expect(sheet.getByRole("button", { name: "Chat", exact: true })).toHaveAttribute("aria-pressed", "true");
  // One list (no separate suggested or recent sections); nothing to send before a chat is chosen.
  await expect(sheet.getByRole("heading", { name: "Suggested" })).toHaveCount(0);
  await expect(sheet.getByRole("list", { name: "Search chats, groups and channels" })).toHaveCount(1);
  await expect(sheet.getByRole("button", { name: "Send", exact: true })).toHaveCount(0);
  await sheet.getByRole("searchbox", { name: "Search chats, groups and channels" }).fill("christ");
  await sheet.getByRole("button", { name: /^Christopher, / }).click();
  // Chosen: the message, the microphone and Send sit in the sheet's footer.
  const footer = sheet.locator(".bottom-sheet-footer");
  await expect(footer.getByRole("button", { name: "Record a voice message" })).toBeVisible();
  await footer.getByRole("textbox", { name: "Add a message (optional)" }).fill("Look at this");
  await expect(footer.getByRole("button", { name: "Record a voice message" })).toHaveCount(0);
  await footer.getByRole("button", { name: "Send", exact: true }).click();
  await expect(sheet).toBeHidden();
  await page.getByRole("button", { name: /Open conversation with Christopher/ }).click();
  const chat = page.getByRole("region", { name: "Conversation with Christopher", exact: true });
  const log = chat.getByRole("log", { name: "Messages" });
  await expect(log).toContainText("Look at this");
  // The link is its own message with the card the sharing app's title made on this device.
  const card = log.locator('[data-component="ChatLinkCard"]').last();
  await expect(card).toContainText("Balcony tomatoes");
  await expect(card).toContainText("example.org");
});

test("a voice message recorded in the share sheet is sent to the chat", async ({ page }) => {
  await fakeMicrophone(page);
  const sheet = await share(page, { title: "Balcony tomatoes", url: "https://example.org/balcony-tomatoes" });
  await sheet.getByRole("searchbox", { name: "Search chats, groups and channels" }).fill("christ");
  await sheet.getByRole("button", { name: /^Christopher, / }).click();
  await sheet.getByRole("button", { name: "Record a voice message" }).click();
  const timer = sheet.getByRole("timer", { name: "Recording time" });
  await expect(timer).toHaveText(/0:0[1-9]/, { timeout: 10_000 });
  await expect(sheet.getByRole("button", { name: "Cancel recording" })).toBeVisible();
  await sheet.getByRole("button", { name: "Send", exact: true }).click();
  await expect(sheet).toBeHidden();
  await page.getByRole("button", { name: /Open conversation with Christopher/ }).click();
  const log = page.getByRole("region", { name: "Conversation with Christopher", exact: true }).getByRole("log", { name: "Messages" });
  await expect(log.locator(".cf-voice").last()).toBeVisible({ timeout: 10_000 });
  await expect(log.locator('[data-component="ChatLinkCard"]').last()).toContainText("Balcony tomatoes");
});

test("a search with no match says so", async ({ page }) => {
  const sheet = await share(page, { text: "Remember the snacks" });
  await sheet.getByRole("searchbox", { name: "Search chats, groups and channels" }).fill("zzzz");
  await expect(sheet.getByRole("status")).toHaveText("No chats match “zzzz”.");
  await expect(sheet.getByRole("button", { name: "New event" })).toHaveCount(0);
});

test("a photo opens the post composer directly", async ({ page }) => {
  const sheet = await share(page, { text: "From the weekend" }, [{ name: "IMG_0412.png", type: "image/png", base64: PIXEL }]);
  await expect(sheet.getByText("IMG_0412.png")).toBeVisible();
  await sheet.getByRole("button", { name: "New post", exact: true }).click();
  const composer = page.getByRole("dialog", { name: "Create post" });
  await expect(composer).toBeVisible();
  await expect(composer.locator("textarea").first()).toHaveValue("");
});

test("a free account sees the subscription requirement when sharing a post", async ({ page }) => {
  const sheet = await share(page, { text: "From the weekend" }, [{ name: "IMG_0412.png", type: "image/png", base64: PIXEL }], true);
  await sheet.getByRole("button", { name: "New post", exact: true }).click();
  await expect(page.getByRole("dialog").getByText("Posting needs a subscription", { exact: true })).toBeVisible();
});

test("a file-only post starts empty and leaves the existing draft intact", async ({ page }) => {
  await page.goto("/#posts");
  const regularPost = page.locator("#main-content .post-composer textarea");
  await regularPost.fill("My regular draft");
  await expect(async () => {
    const drafts = await openDrafts(page.locator("#main-content .post-composer"));
    try {
      await expect(drafts.getByText("My regular draft", { exact: true })).toBeVisible({ timeout: 1000 });
    } finally {
      await drafts.getByRole("button", { name: "Close", exact: true }).click();
    }
  }).toPass({ timeout: 15_000 });

  const sheet = await share(page, { url: "https://example.org/workshop.pdf" }, [
    { name: "Workshop plan.pdf", type: "application/pdf", base64: Buffer.from(samplePdf()).toString("base64") },
  ]);
  await sheet.getByRole("button", { name: "New post", exact: true }).click();
  const composer = page.getByRole("dialog", { name: "Create post" });
  await expect(composer.getByRole("img", { name: "Photo preview", exact: true })).toBeVisible();
  await expect(composer.locator("textarea")).toHaveValue("");
  await composer.locator("textarea").fill("Workshop handout");
  await composer.getByRole("button", { name: "Post", exact: true }).click();
  await expect(composer).toBeHidden();

  await page.goto("/#posts");
  await expect(regularPost).toHaveValue("My regular draft");
});

test("an event page link opens the event composer with the link and title", async ({ page }) => {
  const sheet = await share(page, { title: "Winter makers meetup", text: "https://lu.ma/winter-makers" });
  await expect(sheet.getByTestId("share-event-page")).toHaveText(/Looks like an event page/);
  await sheet.getByRole("button", { name: "New event", exact: true }).click();
  const composer = page.locator('[data-component="EventComposer"]');
  await expect(composer).toBeVisible();
  await expect(composer.getByRole("button", { name: "Continue", exact: true })).toHaveCount(0);
  const refined = await inNewLook(page);
  const create = composer.getByRole("button", { name: refined ? "Create" : "Create event", exact: true });
  await expect(create).toBeVisible();
  // The refined sheet has its place and its link on pages of their own.
  const place = composer.getByRole("searchbox", { name: refined ? "Search spaces by name or address" : "Space", exact: true });
  if (!refined) await expect(place).toBeVisible();
  await expect(composer.getByTestId("event-prefill-note")).toBeVisible();
  await expect(composer.getByRole("textbox", { name: "Event name" })).toHaveValue("Winter makers meetup");
  if (refined) await expect(composer.getByText("https://lu.ma/winter-makers", { exact: true })).toBeVisible();
  else await expect.poll(() => composer.locator('input[type="url"]').evaluateAll((inputs) => inputs.map((input) => (input as HTMLInputElement).value)))
    .toContain("https://lu.ma/winter-makers");
  if (refined) await composer.getByRole("button", { name: /^Where/ }).click();
  await place.fill("xHain");
  await composer.getByRole("button", { name: /xHain Hack/ }).click();
  if (refined) await composer.getByRole("button", { name: "Save", exact: true }).click();
  await create.click();
  await expect(composer).toBeHidden();

});

test("a PDF and its source arrive as a single file in two separate chats", async ({ page }) => {
  const source = "https://example.org/workshop.pdf";
  const sheet = await share(page, { url: source, text: source }, [
    { name: "Workshop plan.pdf", type: "application/pdf", base64: Buffer.from(samplePdf()).toString("base64") },
  ]);
  const preview = sheet.getByRole("region", { name: "1 item" });
  await expect(preview.getByText("2 pages", { exact: false })).toBeVisible();
  await expect(preview.locator("img")).toBeVisible();
  await expect(preview).not.toContainText("example.org");
  await expect(sheet.getByRole("button", { name: "New event" })).toHaveCount(0);
  const first = sheet.getByRole("button", { name: /^Christopher, / });
  const second = sheet.locator("[data-chat-id]").filter({ hasNotText: "Christopher" }).first();
  const secondName = (await second.locator("strong").innerText()).trim();
  await first.click();
  await second.click();
  await expect(sheet.getByText("Sent separately to each – no group is created.")).toBeVisible();
  await sheet.getByRole("button", { name: "Send to 2" }).click();
  await expect(sheet).toBeHidden();
  for (const name of ["Christopher", secondName]) {
    await page.goto("/#chats");
    await page.getByRole("button", { name: `Open conversation with ${name}`, exact: false }).first().click();
    const log = page.getByRole("log", { name: "Messages" });
    await expect(log.getByText("Workshop plan.pdf", { exact: true })).toHaveCount(1);
    await expect(log.getByRole("button", { name: /Download.*Workshop plan/ })).toHaveCount(0);
    await expect(log).not.toContainText(source);
  }
});
