import { expect, test } from "@playwright/test";

test.use({ locale: "de-DE", timezoneId: "Europe/Berlin" });

test("message and list timestamps use the device locale after 24 hours", async ({ page }) => {
  await page.clock.setFixedTime(new Date("2026-10-24T09:30:00Z"));
  const path = "/dev/preview/MessageBubble?chrome=0&variant=older";
  await page.goto(path);
  const stamp = page.locator("time");
  await expect(stamp).toHaveText("11:30");

  await page.clock.setFixedTime(new Date("2026-10-24T09:30:00.001Z"));
  await page.reload();
  await expect(stamp).toHaveText("23.10.2026, 11:30");
  await expect(stamp).toHaveAttribute("datetime", "2026-10-23T09:30:00Z");

  await page.goto("/dev/preview/ChatListItem?chrome=0&variant=older");
  await expect(stamp).toHaveText("23.10.2026, 11:30");
  await expect(page.getByText("Lena")).toBeVisible();
});

test("outgoing messages never offer read-aloud", async ({ page }) => {
  await page.goto("/dev/preview/MessageBubble?chrome=0&variant=outgoing");
  await expect(page.getByText("Hey there, how are you?")).toBeVisible();
  await expect(page.getByRole("button", { name: /Read aloud|Vorlesen/ })).toHaveCount(0);
});
