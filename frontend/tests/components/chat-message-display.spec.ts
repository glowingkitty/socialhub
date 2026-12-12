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

test("read-aloud text shows the spoken prefix in white through completion", async ({ page }) => {
  await page.goto("/dev/preview/MessageBubble?chrome=0&variant=speaking");
  const text = page.locator(".speech-progress");
  await expect(text).toHaveText("Bring the little lamp to the workshop.");
  await expect(text).toHaveCSS("color", "rgb(182, 185, 195)");
  await expect(text.locator(".spoken-text")).toHaveText("Bring the little lamp");
  await expect(text.locator(".spoken-text")).toHaveCSS("color", "rgb(255, 255, 255)");
  await page.goto("/dev/preview/MessageBubble?chrome=0&variant=spoken");
  await expect(text.locator(".spoken-text")).toHaveText("Bring the little lamp to the workshop.");
});
