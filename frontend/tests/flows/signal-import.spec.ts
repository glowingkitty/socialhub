import { expect, test, type Request } from "@playwright/test";
import path from "node:path";
import { openSettings } from "../settings";
import { readFile } from "node:fs/promises";

test("imports Signal contacts offline into the normal contacts store", async ({ page, context }) => {
  await page.goto("/#people");
  await page.getByRole("button", { name: "Add contact", exact: true }).click();
  await page.getByRole("link", { name: "Import instead", exact: true }).click();
  await page.getByRole("button", { name: "Signal", exact: true }).click();
  await expect(page.getByText(/Processed only on this device/)).toBeVisible();
  await expect(page.getByRole("navigation", { name: "Main navigation" })).toBeHidden();
  await page.waitForLoadState("networkidle");

  const requests: string[] = [];
  const recordRequest = (request: Request) => {
    if (/^https?:/.test(request.url())) requests.push(request.url());
  };
  context.on("request", recordRequest);
  await context.setOffline(true);
  await page.getByRole("button", { name: "Try with a sample file" }).click();
  await expect(page.getByText("3 contacts found")).toBeVisible();
  const rows = page.getByRole("list", { name: "Signal contacts" }).getByRole("listitem");
  await expect(rows).toHaveCount(3);
  await expect(rows.nth(0)).toContainText("Juniper Vale");
  await expect(rows.nth(0)).toContainText("+12025550101 · +12025550104");
  await expect(rows.nth(0)).toContainText("Last message 2024-12-06");
  await expect(rows.nth(1)).toContainText("Amir Quill");
  await expect(rows.nth(2)).toContainText("No messages");

  await page.getByRole("searchbox").fill("juniper");
  await page.getByRole("checkbox", { name: "Select all matches" }).check();
  await page.getByRole("button", { name: "Import selected (1)" }).click();
  await expect(page.getByRole("status")).toHaveText("1 contact added.");
  const stored = await page.evaluate(() => JSON.parse((globalThis as any).__shStored("socialhub-ui-demo-v1")!));
  expect(stored.contacts).toHaveLength(1);
  expect(stored.contacts[0]).toMatchObject({
    name: "Juniper Vale", phone: "+12025550101", notes: "Last contact on Signal: 2024-12-06",
    accounts: [
      { platform: "signal", href: "https://signal.me/#p/+12025550101" },
      { platform: "signal", href: "https://signal.me/#p/+12025550104" },
    ],
  });
  expect(JSON.stringify(stored)).not.toContain("NEVER-READ");
  expect(requests).toEqual([]);
  context.off("request", recordRequest);
  await context.setOffline(false);
  await page.getByRole("button", { name: "Done", exact: true }).click();
  await page.getByRole("link", { name: "Import instead", exact: true }).click();
  await page.getByRole("button", { name: "Signal", exact: true }).click();
  await page.waitForLoadState("networkidle");
  context.on("request", recordRequest);
  await context.setOffline(true);
  await page.locator('input[type=file][accept]').setInputFiles(path.resolve("src/lib/signal-import/sample.jsonl"));
  await expect(page.getByRole("checkbox", { name: /Juniper Vale.*Already added/ })).toBeVisible();
  await expect(page.getByRole("checkbox", { name: /Juniper Vale/ })).toBeDisabled();
  await expect(page.getByRole("checkbox", { name: /Amir Quill/ })).toBeEnabled();
  expect(requests).toEqual([]);
});

test("settings leads to Add contact and closing import discards results", async ({ page }) => {
  await page.goto("/#people");
  await openSettings(page, "Data: export and import");
  await expect(page.getByRole("link", { name: "Import contacts" })).toHaveCount(0);
  await page.getByRole("link", { name: "Add a contact" }).click();
  await page.getByRole("link", { name: "Import instead" }).click();
  await page.getByRole("button", { name: "Signal", exact: true }).click();
  await page.locator('input[type=file][accept]').setInputFiles({
    name: "main.jsonl", mimeType: "application/json", buffer: Buffer.from('{"text":"NEVER-READ"}'),
  });
  await expect(page.getByRole("alert")).toContainText("Choose a Signal export");
  await expect(page.getByRole("alert")).not.toContainText("NEVER-READ");
  await page.getByRole("button", { name: "Try with a sample file" }).click();
  await expect(page.getByText("3 contacts found")).toBeVisible();
  await page.getByRole("checkbox", { name: "Select all", exact: true }).check();
  await page.getByRole("button", { name: "Close", exact: true }).click();
  await page.getByRole("link", { name: "Import instead" }).click();
  await page.getByRole("button", { name: "Signal", exact: true }).click();
  await expect(page.getByRole("button", { name: "Try with a sample file" })).toBeVisible();
  expect(await page.evaluate(() => JSON.parse((globalThis as any).__shStored("socialhub-ui-demo-v1") ?? "{}").contacts ?? [])).toEqual([]);
  if (page.viewportSize()!.width >= 900) {
    const sample = await readFile(path.resolve("src/lib/signal-import/sample.jsonl"), "utf8");
    const dataTransfer = await page.evaluateHandle((jsonl) => {
      const data = new DataTransfer();
      data.items.add(new File([jsonl], "main.jsonl"));
      return data;
    }, sample);
    await page.locator(".signal-drop").dispatchEvent("drop", { dataTransfer });
    await expect(page.getByText("3 contacts found")).toBeVisible();
    await dataTransfer.dispose();
  }
});

test("Unicode imports and corrupted browser contacts survive opening People", async ({ page }) => {
  const long = "✦".repeat(400);
  const name = `👩🏽‍💻 🇩🇪 Café \ud83c ${long}`;
  const repairedName = `👩🏽‍💻 🇩🇪 Café � ${long}`;
  const bytes = [
    { recipient: { id: 1, contact: { e164: 12025550101, systemGivenName: name } } },
    { chat: { id: 1, recipientId: 1 } },
  ].map((row) => JSON.stringify(row)).join("\n");
  await page.goto("/?import=signal#add_contact");
  await page.locator('input[type=file][accept]').setInputFiles({
    name: "main.jsonl", mimeType: "application/json", buffer: Buffer.from(bytes),
  });
  await expect(page.getByText("1 contact found")).toBeVisible();
  await expect(page.getByText(repairedName, { exact: true })).toBeVisible();
  await page.getByRole("checkbox", { name: "Select all", exact: true }).check();
  await page.getByRole("button", { name: "Import selected (1)" }).click();
  await expect(page.getByRole("status")).toHaveText("1 contact added.");

  const corrupted = await page.evaluate(async () => {
    const key = "socialhub-ui-demo-v1";
    const state = JSON.parse((globalThis as any).__shStored(key)!);
    state.contacts[0].name = "\ud83c " + state.contacts[0].name;
    state.contacts[0].notes = "\ud83c private synthetic note";
    state.contacts[0].photoId = "synthetic-corrupt-photo";
    state.contacts.push(null, { id: "manual-fake", name: "Fern Manual", phone: "+12025550102", notes: "" });

    await new Promise<void>((resolve, reject) => {
      const open = indexedDB.open("socialhub-ui-demo-photos", 1);
      open.onupgradeneeded = () => open.result.createObjectStore("photos");
      open.onerror = reject;
      open.onsuccess = () => {
        const db = open.result;
        const tx = db.transaction("photos", "readwrite");
        tx.objectStore("photos").put("\ud83c", "synthetic-corrupt-photo");
        tx.oncomplete = () => { db.close(); resolve(); };
        tx.onerror = reject;
      };
    });
    return JSON.stringify(state);
  });
  await page.addInitScript((value) => {
    if (sessionStorage.getItem("test-corrupt-contacts-seeded")) return;
    sessionStorage.setItem("test-corrupt-contacts-seeded", "1");
    localStorage.setItem("socialhub-ui-demo-v1", value);
  }, corrupted);

  await page.goto("/#people");
  const cards = page.getByRole("button", { name: /^View .*👩🏽‍💻/ });
  await expect(cards.first()).toBeVisible();
  const stored = await page.evaluate(() => JSON.parse((globalThis as any).__shStored("socialhub-ui-demo-v1")!).contacts);
  expect(stored).toHaveLength(2);
  expect(stored[0].name).toBe("� " + repairedName);
  expect(stored[0].notes).toBe("� private synthetic note");
  await expect.poll(() => page.evaluate(() => new Promise<unknown>((resolve, reject) => {
    // The unreadable photo was dropped when the clear store was moved into the sealed one.
    const open = indexedDB.open("socialhub-ui-demo-photos-v2", 1);
    open.onerror = reject;
    open.onupgradeneeded = () => { open.result.createObjectStore("keys"); open.result.createObjectStore("items"); };
    open.onsuccess = () => {
      const db = open.result;
      const tx = db.transaction("items");
      const request = tx.objectStore("items").get("synthetic-corrupt-photo");
      tx.oncomplete = () => { db.close(); resolve(request.result); };
      tx.onerror = reject;
    };
  }))).toBeUndefined();

  await page.addInitScript(() => {
    const encode = window.encodeURIComponent;
    window.encodeURIComponent = (value) => {
      if (sessionStorage.getItem("force-avatar-render-error") && String(value).includes("#6b5d50")) {
        throw new URIError("Synthetic avatar render failure");
      }
      return encode(value);
    };
  });
  await page.evaluate(() => sessionStorage.setItem("force-avatar-render-error", "1"));
  await page.reload();
  await expect(page.getByRole("heading", { name: "Contact data recovery" })).toBeVisible();
  await page.evaluate(() => sessionStorage.removeItem("force-avatar-render-error"));
  await page.getByRole("button", { name: "Repair data" }).click();
  await expect(cards.first()).toBeVisible();

  await page.goto("/?recover=contacts#add_contact");
  await page.getByRole("button", { name: "Repair data" }).click();
  await expect(page.getByRole("status")).toHaveText("Local contacts checked and repaired.");
  await page.getByRole("button", { name: "Reset imported contacts" }).click();
  await page.getByRole("button", { name: "Remove imported contacts" }).click();
  await expect(page.getByRole("status")).toHaveText("Imported contacts reset.");
  await page.getByRole("button", { name: "Close", exact: true }).click();
  await expect(page.getByRole("button", { name: "View Fern Manual's profile" }).first()).toBeVisible();
  await expect(cards).toHaveCount(0);
});

test("imports a UTF-8 vCard from the Add contact screen", async ({ page }) => {
  await page.goto("/#people");
  await page.getByRole("button", { name: "Add contact", exact: true }).click();
  await page.getByRole("link", { name: "Import instead", exact: true }).click();
  await page.getByRole("button", { name: /Device contacts/ }).click();
  await page.locator('input[accept*=".vcf"]').setInputFiles({
    name: "testing.vcf",
    mimeType: "text/vcard",
    buffer: Buffer.from("BEGIN:VCARD\r\nVERSION:4.0\r\nFN:Éline Example\r\nTEL;VALUE=uri:tel:+12025550129\r\nEND:VCARD\r\n"),
  });
  await page.getByRole("checkbox", { name: /Éline Example/ }).check();
  await page.getByRole("button", { name: "Import selected (1)" }).click();
  await expect(page.getByRole("heading", { name: "Import complete" })).toBeVisible();
  const saved = await page.evaluate(() => JSON.parse((globalThis as any).__shStored("socialhub-ui-demo-v1")!).contacts);
  expect(saved).toEqual(expect.arrayContaining([expect.objectContaining({ name: "Éline Example", phone: "+12025550129" })]));
});
