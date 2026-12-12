import { expect } from "@playwright/test";

export default async function signalImport(page, { caption }) {
  await page.locator(".add-fab").click();
  await expect(page.getByRole("menuitem", { name: "Import contacts", exact: true })).toBeVisible();
  caption("Open the People plus button and choose Import contacts.");
  await page.waitForTimeout(950);
  await page.getByRole("menuitem", { name: "Import contacts", exact: true }).click();
  await page.getByRole("button", { name: "Signal", exact: true }).click();
  await expect(page.getByRole("heading", { name: "Import from Signal" })).toBeVisible();
  await expect(page.getByRole("navigation", { name: "Main navigation" })).toBeHidden();
  await page.waitForLoadState("networkidle");
  caption("The export is read on this device. Choose a file or try the synthetic sample.");
  await page.waitForTimeout(1000);

  const requests = [];
  const context = page.context();
  context.on("request", (request) => { if (/^https?:/.test(request.url())) requests.push(request.url()); });
  await context.setOffline(true);
  await page.getByRole("button", { name: "Try with a sample file" }).click();
  const list = page.getByRole("list", { name: "Signal contacts" });
  await expect(list.getByRole("listitem")).toHaveCount(3);
  await expect(list.getByRole("listitem").first()).toContainText("Juniper Vale");
  caption("The offline review shows three contacts, ordered by the last message date.");
  await page.waitForTimeout(1450);

  await page.getByRole("searchbox").fill("Juniper");
  await page.getByRole("checkbox", { name: "Select all matches" }).check();
  await expect(page.getByRole("button", { name: "Import selected (1)" })).toBeEnabled();
  caption("Search by name and select the matching contact.");
  await page.waitForTimeout(1200);
  await page.getByRole("button", { name: "Import selected (1)" }).click();
  await expect(page.getByRole("status")).toHaveText("1 contact added.");
  expect(requests).toEqual([]);
  caption("The selected contact is saved in the browser without any network request.");
  await page.waitForTimeout(950);
  await page.getByRole("button", { name: "Close", exact: true }).click();
  await page.getByRole("link", { name: "Import instead" }).click();
  await page.getByRole("button", { name: "Signal", exact: true }).click();
  await page.getByRole("button", { name: "Try with a sample file" }).click();
  await expect(page.getByRole("checkbox", { name: /Juniper Vale.*Already added/ })).toBeDisabled();
  caption("Reopening the sample marks the saved contact as already added.");
  await page.waitForTimeout(900);
}
