import { expect, test } from "@playwright/test";

test("the bare share preview renders the PDF and keeps two recipients selected", async ({ page }) => {
  await page.goto("/dev/preview/ShareIncomingSheet?variant=media&chrome=0");
  const sheet = page.getByRole("dialog", { name: "Share to SocialHub" });
  await expect(sheet.getByText("2 pages", { exact: false })).toBeVisible();
  await expect(sheet.getByRole("button", { name: "New event" })).toHaveCount(0);
  const mara = sheet.getByRole("button", { name: "Mara, Chat" });
  const crew = sheet.getByRole("button", { name: "Climbing crew, Group" });
  await mara.click();
  await crew.focus();
  await page.keyboard.press("Space");
  await expect(mara).toHaveAttribute("aria-pressed", "true");
  await expect(crew).toHaveAttribute("aria-pressed", "true");
  await expect(sheet.getByText("Sent separately to each – no group is created.")).toBeVisible();
  await expect(sheet.getByRole("button", { name: "Send to 2" })).toBeVisible();
});
