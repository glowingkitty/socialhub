import { expect, test } from "@playwright/test";
import { account, enrollAuthenticator, logIn, signUp } from "./backend";

test("the connect card opens Connected accounts and stays closed on every device", async ({ browser }, info) => {
  const person = account("connect-card");
  const proof = process.env.SOCIALHUB_EXPORT_PROOF === "1";
  const options = proof ? { recordVideo: { dir: info.outputPath("video"), size: { width: 1280, height: 720 } } } : {};
  const first = await browser.newContext(options);
  const second = await browser.newContext(options);
  try {
    const page = await first.newPage();
    await signUp(page, person);
    const code = await enrollAuthenticator(page);
    await page.goto("/#posts");
    const card = page.locator("[data-component=ConnectAccountsCard]");
    await expect(card).toBeVisible({ timeout: 20_000 });
    if (proof) await page.screenshot({ path: info.outputPath("card.png") });
    await card.getByRole("button", { name: "Connect accounts" }).click();
    await expect(page.locator('[data-component="BufferSettings"][data-state="disconnected"]')).toBeVisible();
    if (proof) await page.screenshot({ path: info.outputPath("connect-flow.png") });

    await page.goto("/#people");
    await page.goto("/#posts");
    await card.getByRole("button", { name: "Close" }).click();
    await expect(card).toHaveCount(0);
    await page.reload();
    await expect(page.getByRole("form", { name: "Create a post" })).toBeVisible({ timeout: 20_000 });
    await expect(card).toHaveCount(0);

    // A new browser has no local copy: it stays hidden because of the synced preference.
    const other = await second.newPage();
    await logIn(other, person, code);
    await other.goto("/#posts");
    await expect(other.getByRole("form", { name: "Create a post" })).toBeVisible({ timeout: 20_000 });
    await other.waitForTimeout(4_000); // nothing appears
    await expect(other.locator("[data-component=ConnectAccountsCard]")).toHaveCount(0);
  } finally {
    await first.close();
    await second.close();
  }
});
