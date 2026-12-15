import { expect, test } from "@playwright/test";

test("cached pages require the same cursor, account, writer epoch and durable revision", async ({ page }) => {
  await page.goto("/#people");
  const result = await page.evaluate(async () => {
    const { openDeviceDatabase, finished, PAGE_REVISION, readPage, sealPage } =
      await import("/src/lib/backend/chat-page-store.ts" as string) as typeof import("../../src/lib/backend/chat-page-store");
    const db = await openDeviceDatabase();
    try {
      const key = await crypto.subtle.generateKey({ name: "AES-GCM", length: 256 }, false, ["encrypt", "decrypt"]);
      const account = "synthetic-owner", epoch = 5, revision = crypto.randomUUID();
      const query = { id: "synthetic-chat", limit: 40, after: "earlier" };
      const projection = { account, validUntil: Date.now() + 10_000, rows: [{ id: "sample", text: "Synthetic secret" }] };
      const page = (await sealPage(projection, query, revision, key))!;
      const expiredQuery = { ...query, after: "expired" };
      const expired = (await sealPage({ ...projection, validUntil: Date.now() - 1 }, expiredQuery, revision, key))!;
      const tx = db.transaction(["pages", "keys"], "readwrite");
      tx.objectStore("keys").put(key, "device");
      tx.objectStore("keys").put(epoch, "epoch");
      tx.objectStore("keys").put(revision, PAGE_REVISION);
      tx.objectStore("pages").put(page.sealed, page.slot);
      tx.objectStore("pages").put(expired.sealed, expired.slot);
      await finished(tx);
      const same = await readPage(account, query, epoch);
      const expiredRow = await readPage(account, expiredQuery, epoch);
      const other = await readPage("different-user", query, epoch);
      const stolen = await readPage(account, query, epoch - 1);
      const cursor = await readPage(account, { ...query, after: "different" }, epoch);
      const advance = db.transaction("keys", "readwrite");
      advance.objectStore("keys").put(crypto.randomUUID(), PAGE_REVISION);
      await finished(advance);
      // Deliberately retain stale ciphertext: changing the generation must alone make it unusable.
      const stale = await readPage(account, query, epoch).catch(() => null);
      return { same, expiredRow, other, stolen, cursor, stale,
        ciphertext: new TextDecoder().decode(page.sealed.data).includes("Synthetic secret") };
    } finally { db.close(); }
  });
  expect(result).toEqual({ same: [{ id: "sample", text: "Synthetic secret" }], expiredRow: null,
    other: null, stolen: null, cursor: null, stale: null, ciphertext: false });
});

test("split journals reconstruct in integer slot order and older records stay readable", async ({ page }) => {
  await page.goto("/#people");
  const result = await page.evaluate(async () => {
    const { openDeviceDatabase, finished, splitJournal, loadWriterJournal } =
      await import("/src/lib/backend/chat-page-store.ts" as string) as typeof import("../../src/lib/backend/chat-page-store");
    const db = await openDeviceDatabase();
    try {
      const old = JSON.stringify({ v: 2, envelopes: ["opaque old header"] });
      const { header, pages } = splitJournal(JSON.stringify({ v: 3, envelope: "header", pages:
        Array.from({ length: 15 }, (_, slot) => ({ ciphertext: `opaque-${slot}` })) }));
      const write = db.transaction("journal", "readwrite");
      const store = write.objectStore("journal");
      store.put(header, "record");
      for (let slot = pages.length - 1; slot >= 0; slot--) store.put(pages[slot], slot);
      await finished(write);
      const roundTrip = JSON.parse((await loadWriterJournal())!);
      return { old: splitJournal(old), header: JSON.parse(header), roundTrip };
    } finally { db.close(); }
  });
  expect(result.old).toEqual({ header: JSON.stringify({ v: 2, envelopes: ["opaque old header"] }), pages: [] });
  expect(result.header).toEqual({ v: 3, envelope: "header", detached_pages: true });
  expect(result.roundTrip).toEqual({ v: 3, envelope: "header",
    pages: Array.from({ length: 15 }, (_, slot) => ({ ciphertext: `opaque-${slot}` })) });
});
