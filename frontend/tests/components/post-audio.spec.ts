import { expect, test } from "@playwright/test";

test("the audio draft keeps its editable transcript when audio is excluded", async ({ page }) => {
  await page.goto("/dev/preview/PostComposer?chrome=0&variant=audioClip");
  const include = page.getByRole("checkbox", { name: "Include audio" });
  await expect(include).toBeChecked();
  const field = page.getByRole("textbox", { name: "Transcript" });
  await expect(field).toHaveValue("The first seedlings are ready to move outside.");
  await include.uncheck();
  await field.fill("The seedlings are ready.");
  await include.check();
  await expect(field).toHaveValue("The seedlings are ready.");
  await page.getByRole("button", { name: "Remove audio clip" }).click();
  await expect(include).toHaveCount(0);
});
