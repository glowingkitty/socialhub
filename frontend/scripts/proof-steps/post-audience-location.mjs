export default async function postAudienceLocation(page, { width, caption, checkpoint }) {
  async function open(variant) {
    await page.goto(new URL(`/dev/preview/PostComposer?variant=${variant}&width=${width}&chrome=0`, page.url()).href);
    await page.locator('[data-preview-ready="true"]').waitFor({ state: "attached" });
  }
  await open("crosspostPicker");
  await page.getByText("Mastodon turned off:", { exact: false }).waitFor();
  caption("The audience selector shows Buffer destinations. The fifth photo turns Mastodon off.");
  await checkpoint("audience");
  await page.waitForTimeout(1400);
  await page.getByRole("button", { name: "Done", exact: true }).click();
  await page.getByLabel("Your post").fill("Market day!");
  await page.getByRole("button", { name: "Post", exact: true }).waitFor();
  caption("Shortening the draft clears the Bluesky text limit.");
  await page.waitForTimeout(1200);
  await page.getByRole("button", { name: "Audience: Everyone" }).click();
  await page.getByRole("button", { name: "Close friends" }).click();
  await page.getByRole("group", { name: "Also post to your connected accounts" }).waitFor({ state: "hidden" });
  caption("Choosing Close friends hides the Buffer destinations.");
  await page.waitForTimeout(1300);

  await open("photoLocation");
  await page.getByRole("button", { name: "Add location", exact: true }).click();
  await page.getByRole("textbox", { name: "Where is this post from?" }).waitFor();
  if (await page.getByLabel("Selected place").count()) throw new Error("The photo position selected a place.");
  caption("The map opens at the photo’s location. The post has no location until one is chosen.");
  await page.waitForTimeout(1900);
}
