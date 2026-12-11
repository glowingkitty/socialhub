import { expect, test } from "@playwright/test";

test("schedule picker is available in the bare preview", async ({ page }) => {
  await page.goto("/dev/preview/MessageSchedule?variant=date&chrome=0");
  const dialog = page.getByRole("dialog", { name: "Schedule message" });
  await expect(dialog.getByLabel("Date and time")).toBeVisible();
  await expect(dialog.getByRole("button", { name: "Schedule", exact: true })).toBeVisible();
  await dialog.getByRole("button", { name: "Scheduled messages" }).click();
  await expect(dialog.getByText("Coffee at ten?", { exact: false })).toBeVisible();
  await dialog.getByRole("button", { name: "Edit schedule" }).click();
  await expect(dialog.getByLabel("Message", { exact: true })).toHaveValue(/Coffee at ten/);
});
