import { expect, test } from "@playwright/test";
import { chooseAudience, expectAudience } from "../post-composer";

test("the next post remembers the audience after reopening the app", async ({ page }) => {
  await page.goto("/#posts");
  const composer = page.getByRole("form", { name: "Create a post" });
  for (const choice of ["Close friends", "People I've met"] as const) {
    await chooseAudience(composer, choice);
    await page.reload();
    await expect(composer).toBeVisible();
    await expectAudience(composer, choice);
  }
});
