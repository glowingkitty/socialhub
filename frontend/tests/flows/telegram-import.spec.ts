import { expect, test, type Request } from "@playwright/test";
import { readFile } from "node:fs/promises";
import path from "node:path";

const samplePath = path.resolve("src/lib/signal-import/telegram-sample.json");
const signalPath = path.resolve("src/lib/signal-import/sample.jsonl");

test("imports Telegram offline and adds links to a matching Signal contact", async ({ page, context }) => {
  await page.goto("/?import=signal#add_contact");
  await page.waitForLoadState("networkidle");
  // The page is shown and its own fonts are here before the connection goes: "networkidle" alone can
  // come before the first text asks for them.
  await expect(page.getByRole("button", { name: "Try with a sample file" })).toBeVisible();
  await page.evaluate(async () => { await document.fonts.ready; await Promise.all([400, 500, 600, 700].map((weight) => document.fonts.load(`${weight} 16px "Lexend Deca"`))); });
  const requests: string[] = [];
  const record = (request: Request) => { if (/^https?:/.test(request.url())) requests.push(request.url()); };
  context.on("request", record);
  await context.setOffline(true);

  const sample = page.getByRole("button", { name: "Try with a sample file" });
  await sample.click();
  await page.getByRole("checkbox", { name: /Juniper Vale/ }).check();
  await page.getByRole("button", { name: "Import selected (1)" }).click();
  await expect(page.getByRole("status")).toHaveText("1 contact added.");
  const contacts = () => page.evaluate(() => JSON.parse((globalThis as any).__shStored("socialhub-ui-demo-v1")!).contacts);
  const [signal] = await contacts();

  await page.getByRole("button", { name: "Change source" }).click();
  await page.getByRole("button", { name: "Telegram", exact: true }).click();
  await expect(page.getByRole("heading", { name: "Import from Telegram" })).toBeVisible();
  await expect(page.getByText(/On a computer/)).toContainText("result.json");
  await page.locator('input[type=file][accept]').setInputFiles(samplePath);
  await expect(page.getByText("2 people with a number · 1 ignored without a number · 1 invalid number")).toBeVisible();
  await expect(page.getByText("1 new · 1 existing to update · 0 already added", { exact: true })).toBeVisible();
  const juniper = page.getByRole("checkbox", { name: /Juniper Vale.*Existing contact.*Add Telegram link/ });
  await expect(juniper).toBeEnabled();
  await expect(page.getByText("👩🏽‍💻 Élodie", { exact: true })).toBeVisible();
  await expect(page.getByText("No Number", { exact: true })).toHaveCount(0);
  await page.getByRole("checkbox", { name: "Select all", exact: true }).check();
  await page.getByRole("button", { name: "Import selected (2)" }).click();
  await expect(page.getByRole("status")).toHaveText("2 contacts imported.");
  await expect(page.getByText("1 new contact · Added Telegram to 1 existing contact.")).toBeVisible();

  const saved = await contacts();
  expect(saved).toHaveLength(2);
  expect(saved.find((contact: { id: string }) => contact.id === signal.id)).toMatchObject({
    id: signal.id, name: signal.name, phone: signal.phone, notes: signal.notes, importSource: "signal",
    accounts: [
      ...signal.accounts,
      { platform: "telegram", href: "https://t.me/+12025550101", phone: "+12025550101" },
      { platform: "telegram", href: "https://t.me/+12025550104", phone: "+12025550104" },
    ],
  });
  expect(saved[0]).toMatchObject({
    name: "👩🏽‍💻 Élodie", phone: "+12025550106", importSource: "telegram",
    accounts: [{ platform: "telegram", href: "https://t.me/+12025550106" }],
  });
  expect(JSON.stringify(saved)).not.toContain("NEVER-READ");

  await page.getByRole("button", { name: "Change source" }).click();
  await page.getByRole("button", { name: "Telegram", exact: true }).click();
  await sample.click();
  await expect(page.getByText("0 new · 0 existing to update · 2 already added", { exact: true })).toBeVisible();
  await expect(page.getByRole("checkbox", { name: /Juniper Vale.*Already added/ })).toBeDisabled();
  expect(requests).toEqual([]);
  context.off("request", record);
  await context.setOffline(false);
  await page.goto("/#people");
  const telegramOnly = page.getByRole("button", { name: "View 👩🏽‍💻 Élodie's profile", exact: true }).first();
  await expect(telegramOnly).toBeVisible();
  await telegramOnly.click();
  await expect(page.getByRole("link", { name: "Open Telegram +12025550106" })).toBeVisible();
  await expect(page.getByRole("button", { name: "Message", exact: true })).toHaveAttribute("title", /on Telegram$/);
});

test("detects wrong sources and HTML by content and accepts a dropped JSON export", async ({ page }) => {
  await page.goto("/?import=telegram#add_contact");
  const picker = page.locator('input[type=file][accept]');
  await picker.setInputFiles({ name: "renamed.json", mimeType: "application/json", buffer: await readFile(signalPath) });
  await expect(page.getByRole("alert")).toContainText("This is a Signal export. Choose Signal");
  await picker.setInputFiles({
    name: "result.json", mimeType: "application/json", buffer: Buffer.from("<!doctype html><title>Synthetic export</title>"),
  });
  await expect(page.getByRole("alert")).toContainText("export again with Contacts list selected and choose JSON");
  await page.getByRole("button", { name: "Change source" }).click();
  await page.getByRole("button", { name: "Signal", exact: true }).click();
  await picker.setInputFiles({ name: "main.jsonl", mimeType: "application/json", buffer: await readFile(samplePath) });
  await expect(page.getByRole("alert")).toContainText("This is a Telegram export. Choose Telegram");
  await page.getByRole("button", { name: "Change source" }).click();
  await page.getByRole("button", { name: "Telegram", exact: true }).click();
  const dataTransfer = await page.evaluateHandle((json) => {
    const data = new DataTransfer();
    data.items.add(new File([json], "result.json"));
    return data;
  }, await readFile(samplePath, "utf8"));
  await page.locator(".signal-drop").dispatchEvent("drop", { dataTransfer });
  await expect(page.getByRole("list", { name: "Telegram contacts" }).getByRole("listitem")).toHaveCount(2);
  await dataTransfer.dispose();
});

test("recognizes an existing Telegram link even when two saved contacts share its number", async ({ page }) => {
  await page.goto("/?import=telegram#add_contact");
  const sample = page.getByRole("button", { name: "Try with a sample file" });
  await sample.click();
  await page.getByRole("checkbox", { name: /Juniper Vale/ }).check();
  await page.getByRole("button", { name: "Import selected (1)" }).click();
  await expect(page.getByRole("status")).toHaveText("1 contact imported.");

  await page.evaluate(() => {
    const key = "socialhub-ui-demo-v1";
    const state = JSON.parse((globalThis as any).__shStored(key)!);
    state.contacts = [
      { id: "manual-synthetic", name: "First copy", phone: "+1 202-555-0106", notes: "" },
      { id: "linked-synthetic", name: "Second copy", phone: "", notes: "", accounts: [{
        id: "synthetic-link", platform: "telegram", kind: "phone", raw: "https://t.me/+12025550106",
        href: "https://t.me/+12025550106", label: "+12025550106", via: "typed", addedAt: "2026-11-24T12:00:00Z",
      }] },
    ];
    localStorage.setItem(key, JSON.stringify(state));
  });
  await page.reload();
  await sample.click();
  await expect(page.getByText("1 new · 0 existing to update · 1 already added", { exact: true })).toBeVisible();
  await expect(page.getByRole("checkbox", { name: /Élodie.*Already added/ })).toBeDisabled();
  await expect(page.getByRole("checkbox", { name: /Juniper Vale/ })).toBeEnabled();
});

const formats = [
  { name: "plus and bare international digits", signal: "+12025550110", telegram: "12025550110" },
  { name: "spaces, dashes and 00", signal: "00 1 202-555-0110", telegram: "+1 (202) 555-0110" },
  { name: "national and international", signal: "+1 202-555-0110", telegram: "202-555-0110", telegramCode: "+1" },
  { name: "national Signal and bare Telegram", signal: "202 555-0110", telegram: "12025550110", signalCode: "+1" },
];

for (const order of [["signal", "telegram"], ["telegram", "signal"]] as const) {
  for (const format of formats) {
    test(`keeps both messenger links for ${order.join(" then ")} with ${format.name}`, async ({ page }) => {
      const [first, second] = order;
      const exports = {
        signal: {
          name: "main.jsonl",
          buffer: Buffer.from([
            JSON.stringify({ recipient: { id: 1, contact: { e164: format.signal, systemGivenName: "River Sample" } } }),
            JSON.stringify({ chat: { id: 1, recipientId: 1 } }),
          ].join("\n")),
        },
        telegram: {
          name: "result.json",
          buffer: Buffer.from(JSON.stringify({ contacts: { list: [{ first_name: "River Sample", phone_number: format.telegram }] } })),
        },
      };
      const code = { signal: format.signalCode, telegram: format.telegramCode };
      async function load(source: typeof first | typeof second) {
        await page.goto(`/?import=${source}#add_contact`);
        if (code[source]) await page.getByRole("textbox", { name: /Calling code for national numbers/ }).fill(code[source]!);
        await page.locator("input[type=file][accept]").setInputFiles({ ...exports[source], mimeType: "application/json" });
        const row = page.getByRole("checkbox", { name: /River Sample/ });
        await expect(row).toBeVisible();
        return row;
      }
      const stored = () => page.evaluate(() => JSON.parse((globalThis as any).__shStored("socialhub-ui-demo-v1")!).contacts);

      await (await load(first)).check();
      await page.getByRole("button", { name: "Import selected (1)" }).click();
      await expect(page.getByRole("status")).toBeVisible();
      const [original] = await stored();

      const match = await load(second);
      await expect(match).toBeEnabled();
      await expect(page.getByText("0 new · 1 existing to update · 0 already added")).toBeVisible();
      await match.check();
      await page.getByRole("button", { name: "Import selected (1)" }).click();
      const messenger = second === "telegram" ? "Telegram" : "Signal";
      await expect(page.getByText(`0 new contacts · Added ${messenger} to 1 existing contact.`)).toBeVisible();
      const merged = await stored();
      expect(merged).toHaveLength(1);
      expect(merged[0]).toMatchObject({ id: original.id, name: "River Sample", phone: "+12025550110" });
      expect(merged[0].accounts.map((link: { href: string }) => link.href).sort()).toEqual([
        "https://signal.me/#p/+12025550110", "https://t.me/+12025550110",
      ]);
      for (const source of order) {
        await expect(await load(source)).toBeDisabled();
        await expect(page.getByRole("button", { name: "Import selected (0)" })).toBeDisabled();
      }
      expect(await stored()).toEqual(merged);

      await page.goto("/#people");
      await page.getByRole("button", { name: "View River Sample's profile", exact: true }).first().click();
      await expect(page.getByRole("link", { name: "Open Signal +12025550110" })).toHaveAttribute("href", "https://signal.me/#p/+12025550110");
      await expect(page.getByRole("link", { name: "Open Telegram +12025550110" })).toHaveAttribute("href", "https://t.me/+12025550110");
      await expect(page.getByRole("button", { name: "Message", exact: true })).toHaveAttribute("title", /on Signal$/);
    });
  }
}
