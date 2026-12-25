import { expect } from "@playwright/test";

// Learn more (docs/specs/learn-more.md): the header info button opens it; one section per use case
// with the real app UI; one Privacy link per section opens a short sheet.
export default async function (page, { caption, checkpoint }) {
  const button = page.getByRole("button", { name: "More information about SocialHub" });
  await expect(button).toBeVisible();
  caption("The info button in the header opens Learn more.");
  await checkpoint("header-button");
  await button.click();
  const layer = page.locator('[data-component="LearnMorePage"]');
  await expect(layer.getByRole("heading", { level: 1 })).toBeVisible();
  caption("What you can do, one use case at a time.");
  await checkpoint("explainer-top");
  await page.waitForTimeout(900);
  const sections = layer.locator(".lm-use");
  for (let i = 0; i < 7; i += 1) {
    await sections.nth(i).evaluate((element) => element.scrollIntoView({ block: "start", behavior: "smooth" }));
    await page.waitForTimeout(700);
    await checkpoint(`use-${i + 1}`);
  }
  await layer.locator("#lm-remember").evaluate((element) => element.scrollIntoView({ block: "start" }));
  await layer.locator("#lm-remember").getByRole("button", { name: "Privacy" }).click();
  const sheet = page.getByRole("dialog", { name: "Privacy: Remember where you met" });
  await expect(sheet).toBeVisible();
  await page.waitForTimeout(700);
  caption("Each Privacy link opens a short sheet for that topic.");
  await checkpoint("privacy-sheet");
  await sheet.getByText("Technical details").click();
  await page.waitForTimeout(500);
  caption("Code and the full data list sit one level deeper.");
  await checkpoint("privacy-technical");
  await sheet.getByRole("button", { name: "Close" }).click();
  await layer.getByRole("button", { name: "Close and go back to the app" }).click();
  await expect(layer).toHaveCount(0);
  await checkpoint("closed");
}
