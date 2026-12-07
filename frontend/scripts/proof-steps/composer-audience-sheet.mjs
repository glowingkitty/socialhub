export default async function composerAudienceSheet(page, { width, caption, checkpoint }) {
  await page.goto(new URL(`/dev/preview/PostComposer?variant=composerCompact&chrome=0&width=${width}`, page.url()).href);
  await page.locator('[data-preview-ready="true"]').waitFor({ state: "attached" });
  const row = page.getByRole("list", { name: "Attachments" });
  const toolbar = page.getByRole("group", { name: "Post attachments and audience" });
  const post = toolbar.getByRole("button", { name: "Post", exact: true });
  const audience = toolbar.getByRole("button", { name: "Audience: Everyone" });
  await post.waitFor();
  if (!await post.isEnabled()) throw new Error("The composer’s primary action is disabled.");
  if (!await toolbar.evaluate((el) => el.scrollWidth <= el.clientWidth)) throw new Error("The toolbar overflows.");
  caption("Attachments and actions each stay in a single row.");
  await checkpoint("toolbar");
  await page.waitForTimeout(900);
  if (await row.evaluate((el) => el.scrollWidth > el.clientWidth)) {
    await row.hover();
    await page.mouse.wheel(250, 0);
    await page.waitForTimeout(650);
  }
  await audience.click();
  const sheet = page.getByRole("dialog", { name: "Choose audience" });
  await sheet.getByRole("heading", { name: "Also post to your connected accounts" }).waitFor();
  await sheet.getByText("Mastodon turned off", { exact: false }).waitFor();
  await page.waitForTimeout(200);
  caption("Everyone opens the audience sheet with connected accounts and the attachment restriction.");
  await checkpoint("everyone");
  await page.waitForTimeout(1400);
  await sheet.getByRole("button", { name: "Close friends" }).click();
  await sheet.waitFor({ state: "hidden" });
  await toolbar.getByRole("button", { name: "Audience: Close friends" }).waitFor();
  caption("A private audience closes the sheet and excludes connected accounts.");
  await page.waitForTimeout(1000);
}
