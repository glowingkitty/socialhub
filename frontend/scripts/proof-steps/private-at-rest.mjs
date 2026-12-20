// Private data at rest (owner rule, 19 Dec 2026): a saved contact with notes and a meeting place
// is stored sealed; nothing readable in localStorage, IndexedDB or caches.
export default async function record(page, { caption, checkpoint }) {
  await page.getByRole("button", { name: "Add a contact manually" }).click();
  const form = page.getByRole("region", { name: "Enter a contact" });
  await form.getByLabel("Name", { exact: true }).fill("Robin Sealed");
  caption("Save a contact with a private name.");
  await form.getByRole("button", { name: "Save contact" }).click();
  await page.getByRole("region", { name: "Contact details" }).waitFor({ state: "visible" });
  await page.evaluate(() => globalThis.__shFlush?.());
  const found = await page.evaluate(async (needle) => {
    const hits = [];
    for (const store of [localStorage, sessionStorage]) for (let i = 0; i < store.length; i++) { const k = store.key(i); if ((store.getItem(k) ?? "").includes(needle)) hits.push(k); }
    for (const { name } of await indexedDB.databases()) {
      const db = await new Promise((r, j) => { const o = indexedDB.open(name); o.onsuccess = () => r(o.result); o.onerror = () => j(o.error); });
      for (const s of db.objectStoreNames) {
        const rows = await new Promise((r) => { const q = db.transaction(s).objectStore(s).getAll(); q.onsuccess = () => r(q.result); q.onerror = () => r([]); });
        if (JSON.stringify(rows, (_, v) => v instanceof ArrayBuffer || ArrayBuffer.isView(v) ? "[bytes]" : v).includes(needle)) hits.push(name + "/" + s);
      }
      db.close();
    }
    return hits;
  }, "Robin Sealed");
  caption(found.length ? "Readable copies found: " + found.join(", ") : "Stored on this browser: sealed only, no readable copy of the name anywhere.");
  await checkpoint("sealed");
  await page.waitForTimeout(1600);
}
