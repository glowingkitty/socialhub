// Posts in the refined design: open a post, its comments, then the plus button further down the page.
export default async function steps(page) {
  const wait = (ms) => page.waitForTimeout(ms);
  await wait(800);
  await page.locator(".post-card .media-button").first().click(); await wait(1500);
  await page.locator(".media-actions button").nth(1).click(); await wait(1500);
  await page.locator(".comment-drawer").getByRole("button", { name: "Close comments" }).click(); await wait(700);
  await page.locator(".viewer-close").click(); await wait(900);
  await page.evaluate(() => window.scrollTo({ top: 900, behavior: "smooth" })); await wait(1200);
  await page.locator(".add-fab").evaluate((b) => b.click()); await wait(1200);
  await page.keyboard.type("Tea on Saturday?", { delay: 60 }); await wait(700);
  await page.keyboard.press("Escape"); await wait(1200);
}
