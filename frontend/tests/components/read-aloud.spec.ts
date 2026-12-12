import { expect, test } from "@playwright/test";

test("the read-aloud progress ring opens download details", async ({ page }) => {
  await page.goto("/dev/preview/ReadAloudButton?chrome=0&variant=progress");
  const ring = page.getByRole("button", { name: /Speech download, 44%/ });
  await expect(ring).toBeVisible();
  await expect(ring.locator("circle[pathLength]")).toHaveAttribute("stroke-dashoffset", /^56\./);
  await ring.click();
  const details = page.getByRole("dialog", { name: "Speech model download" });
  await expect(details).toContainText("176.4 MB of 401.3 MB downloaded");
  await expect(details).toContainText("4.3 MB/s");
  await expect(details.getByRole("progressbar")).toHaveJSProperty("value", 176_400_000);
  await details.getByRole("button", { name: "Close", exact: true }).click();
  await expect(details).toHaveCount(0);
  await expect(ring).toBeFocused();
});

test("consent, mobile-data wait, disabled and error states are readable", async ({ page }) => {
  await page.goto("/dev/preview/ReadAloudButton?chrome=0&variant=consent");
  await expect(page.getByRole("dialog")).toContainText("401 MB");
  await page.goto("/dev/preview/ReadAloudButton?chrome=0&variant=wifi");
  await page.getByRole("button", { name: /Show details/ }).click();
  await expect(page.getByRole("dialog")).toContainText("Waiting for Wi-Fi");
  await page.goto("/dev/preview/ReadAloudButton?chrome=0&variant=disabled");
  await expect(page.getByRole("button", { name: "Speak message" })).toBeDisabled();
  await page.goto("/dev/preview/ReadAloudButton?chrome=0&variant=error");
  await expect(page.getByRole("status")).toContainText("Couldn’t download the speech model");
});
