import { expect, test } from "@playwright/test";

test("Storage lists and deletes a downloaded model across reloads", async ({ page }) => {
  await page.goto("/dev/preview/StorageSettings?chrome=0");
  await page.evaluate(async () => {
    const cache = await caches.open("socialhub-whistle-v1");
    await cache.put("/models/whistle/whistle.cact", new Response(new Uint8Array(16_919_407)));
  });
  await page.reload();
  // A row with the count; the models open in a sheet.
  await expect(page.getByTestId("downloaded-models-row")).toContainText("1");
  await page.getByTestId("downloaded-models-row").click();
  const models = page.getByRole("dialog", { name: "On-device models" });
  await expect(models.getByText("Whistle transcription")).toBeVisible();
  await expect(models.getByText("16.92 MB")).toBeVisible();
  const modelRow = models.getByRole("listitem").filter({ hasText: "Whistle transcription" });
  await expect(modelRow).toHaveCSS("display", "flex");
  await expect(modelRow.locator(".storage-name")).toHaveCSS("display", "grid");

  await models.getByRole("button", { name: "Delete Whistle transcription" }).click();
  await expect(models.getByText("Whistle transcription")).toHaveCount(0);
  await page.reload();
  await expect(page.getByTestId("downloaded-models-row")).toContainText("None");
  await page.getByTestId("downloaded-models-row").click();
  await expect(models.getByText("Whistle transcription")).toHaveCount(0);
  await expect(models.getByRole("button", { name: "Download speech model" })).toHaveCount(0);
});
