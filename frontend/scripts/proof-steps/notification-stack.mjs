import { expect } from "@playwright/test";

export default async function notificationStack(page, { caption, checkpoint }) {
  const region = page.getByRole("region", { name: "Notifications" });
  const banner = region.locator(".notification-banner");
  const count = region.locator(".notification-count");
  await expect(count).toHaveText("3");
  await expect(banner).toContainText("river_jo");
  caption("Three notifications are queued. The front card is the only one with controls.");
  await checkpoint("three-cards");

  await region.getByRole("button", { name: "Dismiss notification" }).click();
  await expect(banner).toContainText("mika_42");
  await expect(count).toHaveText("2");
  caption("Closing the front card brings the next notification forward.");
  await page.waitForTimeout(650);

  const box = await banner.boundingBox();
  const x = box.x + box.width / 2;
  const y = box.y + box.height / 2;
  await page.mouse.move(x, y);
  await page.mouse.down();
  await page.mouse.move(x, y - 70, { steps: 8 });
  await page.mouse.up();
  await page.mouse.move(2, 200);
  await expect(banner).toContainText("sam accepted your request");
  await expect(count).toHaveCount(0);
  caption("Swiping up reveals the last notification.");
  await expect(banner).toHaveCount(0, { timeout: 7000 });
  caption("The last notification closes after five seconds.");
}
