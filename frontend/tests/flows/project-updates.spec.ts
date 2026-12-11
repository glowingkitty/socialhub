import { test } from "@playwright/test";
// @ts-expect-error The same plain JavaScript flow drives the demo recording.
import steps from "../../scripts/proof-steps/project-updates.mjs";

test("a post references a project and contributes its attachments to the project gallery", async ({ page }) => {
  await page.goto("/#posts");
  await steps(page);
});
