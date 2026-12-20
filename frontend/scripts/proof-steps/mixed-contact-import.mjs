import { expect } from "@playwright/test";

const phone = (index) => `+12025550${100 + index}`;
const signalName = (index) => `Harbor Sample ${String(index).padStart(2, "0")}`;
const telegramName = (index) => `Telegram Sample ${index}`;
const range = (size, start = 0) => Array.from({ length: size }, (_, index) => start + index);
const signalFile = range(40).flatMap((index) => [
  { recipient: { id: index + 1, contact: { e164: phone(index), systemGivenName: signalName(index) } } },
  { chat: { id: index + 1, recipientId: index + 1 } },
]).map((row) => JSON.stringify(row)).join("\n");

const telegramFile = JSON.stringify({ contacts: { list: [...range(16), ...range(8, 40)].map((index) => ({
  first_name: telegramName(index),
  phone_number: index % 2 === 0 ? phone(index).slice(1) : `00 1 202-555-${String(100 + index).padStart(4, "0")}`,
})) } });

async function seedPhotos(page) {
  return page.evaluate(async () => {
    const key = "socialhub-ui-demo-v1";
    const state = JSON.parse(localStorage.getItem(key));
    const contacts = [...state.contacts.slice(0, 3), ...state.contacts.slice(-3)];
    const canvas = document.createElement("canvas");
    canvas.width = 64;
    canvas.height = 64;
    const brush = canvas.getContext("2d");
    brush.fillStyle = "#9b503a";
    brush.fillRect(0, 0, 64, 64);
    brush.fillStyle = "#f5ccab";
    brush.fillRect(18, 18, 28, 28);
    const blob = await new Promise((resolve) => canvas.toBlob(resolve, "image/png"));
    await new Promise((resolve, reject) => {
      const request = indexedDB.open("socialhub-ui-demo-photos", 1);
      request.onupgradeneeded = () => request.result.createObjectStore("photos");
      request.onerror = reject;
      request.onsuccess = () => {
        const db = request.result;
        const tx = db.transaction("photos", "readwrite");
        for (const [index, contact] of contacts.entries()) {
          contact.photoId = `synthetic-mixed-import-${index}`;
          tx.objectStore("photos").put(blob, contact.photoId);
        }
        tx.oncomplete = () => { db.close(); resolve(); };
        tx.onerror = reject;
      };
    });
    localStorage.setItem(key, JSON.stringify(state));
    return Object.fromEntries(state.contacts.map(({ id, name, photoId }) => [name, { id, photoId }]));
  });
}

export default async function mixedImport(page, { caption }) {
  const context = page.context();
  const origin = new URL(page.url()).origin;
  const errors = [];
  page.on("pageerror", (error) => errors.push(error.message));
  const pick = (name, text) => page.locator("input[type=file][accept]").setInputFiles({
    name, mimeType: "application/json", buffer: Buffer.from(text),
  });
  const selectAll = () => page.getByRole("checkbox", { name: "Select all", exact: true }).check();
  const stored = () => page.evaluate(() => JSON.parse(globalThis.__shStored("socialhub-ui-demo-v1")).contacts);

  await page.goto(`${origin}/?import=signal#add_contact`);
  await pick("main.jsonl", signalFile);
  await expect(page.getByText("40 contacts found")).toBeVisible();
  await selectAll();
  await page.getByRole("button", { name: "Import selected (40)" }).click();
  await expect(page.getByRole("status")).toHaveText("40 contacts added.");
  caption("Import 40 synthetic Signal contacts before adding Telegram.");
  await page.waitForTimeout(1250);
  const original = await seedPhotos(page);

  await page.goto(`${origin}/?import=telegram#add_contact`);
  await page.waitForLoadState("networkidle");
  await expect(page.getByRole("heading", { name: "Import from Telegram" })).toBeVisible();
  caption("The existing contact book includes synthetic photos saved in IndexedDB.");
  await page.waitForTimeout(1000);
  const requests = [];
  const record = (request) => { if (/^https?:/.test(request.url())) requests.push(request.url()); };
  context.on("request", record);
  await context.setOffline(true);
  await pick("result.json", telegramFile);
  await expect(page.getByText("8 new · 16 existing to update · 0 already added")).toBeVisible();
  caption("Telegram review shows eight new contacts and sixteen existing contacts to update.");
  await page.waitForTimeout(1700);

  await selectAll();
  await page.getByRole("button", { name: "Import selected (24)" }).click();
  await expect(page.getByText("8 new contacts · Added Telegram to 16 existing contacts.")).toBeVisible();
  const contacts = await stored();
  expect(contacts).toHaveLength(48);
  for (const index of range(40)) {
    const contact = contacts.find((row) => row.name === signalName(index));
    expect(contact.id).toBe(original[contact.name].id);
    expect(contact.photoId).toBe(original[contact.name].photoId);
    expect(contact.accounts.map((account) => account.platform)).toEqual(index < 16 ? ["signal", "telegram"] : ["signal"]);
  }
  expect(requests).toEqual([]);
  caption("The import adds sixteen Telegram links and creates eight contacts without network requests.");
  await page.waitForTimeout(1800);
  context.off("request", record);
  await context.setOffline(false);
  await page.goto(`${origin}/#people`);

  const telegramOnly = page.getByRole("button", { name: `View ${telegramName(40)}'s profile`, exact: true }).first();
  await telegramOnly.scrollIntoViewIfNeeded();
  await expect(telegramOnly).toBeVisible();
  caption("A Telegram-only contact appears in the People grid.");
  await page.waitForTimeout(1500);
  const shared = page.getByRole("button", { name: `View ${signalName(0)}'s profile`, exact: true }).first();
  await shared.click();
  const signal = page.getByRole("link", { name: `Open Signal ${phone(0)}` });
  const telegram = page.getByRole("link", { name: `Open Telegram ${phone(0)}` });
  await signal.scrollIntoViewIfNeeded();
  await expect(signal).toBeVisible();
  await expect(telegram).toBeVisible();
  await expect(page.getByRole("button", { name: "Message", exact: true })).toHaveAttribute("title", /on Signal$/);
  expect(errors).toEqual([]);
  caption("The same profile displays both messenger icons and Message still prefers Signal.");
  await page.waitForTimeout(1600);
}
