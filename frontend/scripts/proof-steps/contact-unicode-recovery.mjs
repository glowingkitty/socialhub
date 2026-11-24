import { expect } from "@playwright/test";

export default async function recovery(page, { caption }) {
  const name = "👩🏽‍💻 Café 🇩🇪";
  const data = [
    { recipient: { id: 1, contact: { e164: 12025550101, systemGivenName: name } } },
    { chat: { id: 1, recipientId: 1 } },
  ].map((row) => JSON.stringify(row)).join("\n");
  await page.locator('input[type=file][accept=".jsonl"]').setInputFiles({
    name: "main.jsonl", mimeType: "application/json", buffer: Buffer.from(data),
  });
  await expect(page.getByText(name, { exact: true })).toBeVisible();
  caption("A synthetic Signal contact contains a joined emoji, an accent and a flag.");
  await page.waitForTimeout(950);
  await page.getByRole("checkbox", { name: "Select all", exact: true }).check();
  await page.getByRole("button", { name: "Import selected (1)" }).click();
  await expect(page.getByRole("status")).toHaveText("1 contact added.");
  await page.evaluate(async () => {
    const key = "socialhub-ui-demo-v1";
    const state = JSON.parse(localStorage.getItem(key));
    Object.assign(state.contacts[0], { name: "\ud83c " + state.contacts[0].name, photoId: "synthetic-bad-photo" });
    localStorage.setItem(key, JSON.stringify(state));
    await new Promise((resolve, reject) => {
      const open = indexedDB.open("socialhub-ui-demo-photos", 1);
      open.onupgradeneeded = () => open.result.createObjectStore("photos");
      open.onerror = reject;
      open.onsuccess = () => {
        const db = open.result;
        const tx = db.transaction("photos", "readwrite");
        tx.objectStore("photos").put("\ud83c", "synthetic-bad-photo");
        tx.oncomplete = () => { db.close(); resolve(); };
        tx.onerror = reject;
      };
    });
  });
  const target = new URL(page.url());
  target.searchParams.delete("import");
  target.hash = "people";
  await page.goto(target.href);
  const card = page.getByRole("button", { name: `View � ${name}'s profile` }).first();
  await card.scrollIntoViewIfNeeded();
  await expect(card).toBeVisible();
  await expect.poll(() => page.evaluate(() =>
    JSON.parse(localStorage.getItem("socialhub-ui-demo-v1")).contacts[0].name
  )).toBe("� " + name);
  await expect.poll(() => page.evaluate(() => new Promise((resolve, reject) => {
    const open = indexedDB.open("socialhub-ui-demo-photos", 1);
    open.onerror = reject;
    open.onsuccess = () => {
      const db = open.result;
      const tx = db.transaction("photos");
      const request = tx.objectStore("photos").get("synthetic-bad-photo");
      tx.oncomplete = () => { db.close(); resolve(request.result === undefined); };
      tx.onerror = reject;
    };
  }))).toBe(true);
  caption("People opens with the repaired contact and removes the unreadable IndexedDB photo record.");
  await page.waitForTimeout(1250);
  target.searchParams.set("recover", "contacts");
  target.hash = "add_contact";
  await page.goto(target.href);
  await page.getByRole("button", { name: "Repair data" }).click();
  await expect(page.getByRole("status")).toHaveText("Local contacts checked and repaired.");
  caption("Contact data recovery can also repair local records on demand.");
  await page.waitForTimeout(1150);
}
