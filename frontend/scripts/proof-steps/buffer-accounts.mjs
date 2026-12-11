export default async function (page, { checkpoint, caption }) {
  const accountRows = page.locator(".buffer-account");
  await accountRows.first().waitFor();
  await page.getByRole("button", { name: "Add another Buffer account" }).click();
  await page.getByLabel("Buffer API key").fill("synthetic-demo-3c2b");
  await page.getByRole("button", { name: "Connect", exact: true }).click();
  await accountRows.nth(1).waitFor();
  await page.getByRole("checkbox", { name: /Ada’s studio/ }).check();
  await page.getByText("Saved.", { exact: true }).waitFor();
  caption("Connect a second Buffer account and choose its channel.");
  await checkpoint("two-accounts");
  await accountRows.nth(1).getByRole("button", { name: "Disconnect…" }).click();
  await accountRows.nth(1).getByRole("button", { name: "Disconnect Buffer" }).click();
  await accountRows.nth(1).waitFor({ state: "detached" });
  if (await accountRows.count() !== 1) throw new Error("The first account should stay connected.");
  caption("Disconnect the second account while keeping the first connected.");
}
