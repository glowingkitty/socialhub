import { expect, test } from "@playwright/test";
import path from "node:path";

test("imports Signal contacts offline into the normal contacts store", async ({ page, context }) => {
  await page.goto("/#people");
  await page.locator(".add-fab").click();
  await page.getByRole("link", { name: "Import contacts" }).click();
  await expect(page.getByText(/Processed only on this device/)).toBeVisible();
  await expect(page.getByRole("navigation", { name: "Main navigation" })).toBeHidden();
  await page.waitForLoadState("networkidle");

  const requests: string[] = [];
  context.on("request", (request) => {
    if (/^https?:/.test(request.url())) requests.push(request.url());
  });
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
  const stored = await page.evaluate(() => JSON.parse(localStorage.getItem("socialhub-ui-demo-v1")!));
  expect(stored.contacts).toHaveLength(1);
  expect(stored.contacts[0]).toMatchObject({
    name: "Juniper Vale", phone: "+12025550101", notes: "Last contact on Signal: 2024-12-06",
    accounts: [
      { platform: "signal", href: "https://signal.me/#p/+12025550101" },
      { platform: "signal", href: "https://signal.me/#p/+12025550104" },
    ],
  });
  expect(JSON.stringify(stored)).not.toContain("NEVER-READ");
  await page.getByRole("button", { name: "Close", exact: true }).click();
  await page.getByRole("link", { name: "Import contacts" }).click();
  await page.locator('input[type=file][accept=".jsonl"]').setInputFiles(path.resolve("src/lib/signal-import/sample.jsonl"));
  await expect(page.getByText("Already added", { exact: false })).toBeVisible();
  await expect(page.getByRole("checkbox", { name: /Juniper Vale/ })).toBeDisabled();
  await expect(page.getByRole("checkbox", { name: /Amir Quill/ })).toBeEnabled();
  expect(requests).toEqual([]);
});

test("opens from settings, discards results on close, and rejects an unrelated file", async ({ page }) => {
  await page.goto("/#people");
  await page.getByRole("button", { name: "Open settings" }).click();
  await page.getByRole("link", { name: "Import from Signal" }).click();
  await page.locator('input[type=file][accept=".jsonl"]').setInputFiles({
    name: "main.jsonl", mimeType: "application/json", buffer: Buffer.from('{"text":"NEVER-READ"}'),
  });
  await expect(page.getByRole("alert")).toContainText("Choose a Signal export");
  await expect(page.getByRole("alert")).not.toContainText("NEVER-READ");
  await page.getByRole("button", { name: "Try with a sample file" }).click();
  await expect(page.getByText("3 contacts found")).toBeVisible();
  await page.getByRole("checkbox", { name: "Select all", exact: true }).check();
  await page.getByRole("button", { name: "Close", exact: true }).click();
  await page.getByRole("link", { name: "Import contacts" }).click();
  await expect(page.getByRole("button", { name: "Try with a sample file" })).toBeVisible();
  expect(await page.evaluate(() => JSON.parse(localStorage.getItem("socialhub-ui-demo-v1") ?? "{}").contacts ?? [])).toEqual([]);
});
