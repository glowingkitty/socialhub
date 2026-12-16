import { expect } from "@playwright/test";

export default async function (page, { checkpoint, caption }) {
  // The recorder runs Linux Chromium; show the Apple-device behaviour.
  await page.evaluate(() => Object.defineProperty(navigator, "platform", { get: () => "iPhone" }));
  await page.getByRole("button", { name: "View xHain Hack & Makespace", exact: true }).click();
  const space = page.getByRole("region", { name: "Space details" });
  const navigate = space.locator(".gathering-action-row").getByText("Navigate", { exact: true });
  await navigate.scrollIntoViewIfNeeded();
  const button = space.getByRole("button", { name: "Navigate", exact: true });
  if (await button.count()) {
    await button.click();
    const sheet = page.getByRole("dialog", { name: "Navigate" });
    await expect(sheet.getByRole("link", { name: "Apple Maps" })).toBeVisible();
    await expect(sheet.getByRole("link", { name: "Google Maps" })).toBeVisible();
    caption("Apple devices choose Apple Maps or Google Maps.");
    await page.waitForTimeout(1200); // the sheet slides in
    await checkpoint("navigate-choice");
  } else {
    await expect(space.getByRole("link", { name: "Navigate" })).toHaveAttribute("href", /google\.com\/maps\/dir/);
    caption("Other devices open Google Maps directly.");
    await checkpoint("navigate-direct");
  }
}
