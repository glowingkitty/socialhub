import assert from "node:assert/strict";

export default async function (page, { device, caption, checkpoint }) {
  await page.getByRole("heading", { name: "SocialHub", exact: true }).waitFor();
  assert.equal(await page.evaluate(() => document.documentElement.scrollWidth <= innerWidth), true);
  caption("The catalog opens with typography and the active palette.");
  await checkpoint("foundations-light");
  await page.getByLabel("Appearance").selectOption("dark");
  await page.waitForFunction(() => getComputedStyle(document.querySelector(".design-header .button")).backgroundColor === "rgb(246, 177, 142)");
  caption("Dark appearance updates the catalog and its specimens.");
  await checkpoint("foundations-dark");
  await page.getByRole("button", { name: "Edit locally" }).click();
  await page.getByLabel("Token", { exact: true }).selectOption("accent");
  await page.getByLabel("New CSS value").fill("#8ec9fd");
  await page.getByRole("button", { name: "Apply preview" }).click();
  await page.waitForFunction(() => getComputedStyle(document.querySelector(".design-editor .button.primary")).backgroundColor === "rgb(142, 201, 253)");
  assert.match(await page.getByLabel("Change list").inputValue(), /Terracotta, dark.*--accent.*#8ec9fd/);
  caption("An accent override updates the preview and the copyable change list.");
  if (device === "phone") await page.getByLabel("Change list").scrollIntoViewIfNeeded();
  await checkpoint("local-edits");
  await page.getByRole("button", { name: "Copy changes" }).click();
  await page.locator("#design-editor [role=status]").filter({ hasText: /Changes copied|Changes selected/ }).waitFor();
  await page.getByRole("link", { name: "Molecules", exact: true }).click();
  await page.getByRole("heading", { name: "Chat bubbles" }).scrollIntoViewIfNeeded();
  caption("The molecule examples include incoming, outgoing and deleted messages.");
  await checkpoint("molecules");
  await page.getByRole("button", { name: "Open report sheet" }).click();
  const sheet = page.getByRole("dialog", { name: "Report post" });
  await sheet.waitFor();
  caption("The report opens as a sheet on phones and a centred card on wide screens.");
  await checkpoint("sheet");
  await sheet.getByRole("button", { name: "Harassment" }).click();
  await sheet.getByText("Checking…", { exact: true }).waitFor();
  caption("A sample report shows a checking state and a result.");
  await sheet.getByRole("heading", { name: /doesn’t break the community guidelines/ }).waitFor();
}
