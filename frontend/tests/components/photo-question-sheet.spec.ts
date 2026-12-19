import { expect, test } from "@playwright/test";

// The routine photo question sheet (PhotoQuestionSheet): who and where you met, why you are asked,
// the photo, three answers and "Learn more" opening the privacy policy's profile photo section.
test("the sheet explains the routine check and offers yes, no and not sure", async ({ page }) => {
  await page.goto("/dev/preview/PhotoQuestionSheet?chrome=0");
  const sheet = page.locator('[data-component="PhotoQuestionSheet"]');
  await expect(sheet.getByRole("heading", { name: "Quick routine check" })).toBeVisible();
  await expect(sheet.getByText("You met Alex at Café Linde last week. Does this photo look like them?", { exact: false })).toBeVisible();
  await expect(sheet.getByText("This is a routine, random check. It doesn't mean anyone was reported or that anything is wrong with Alex.", { exact: false })).toBeVisible();
  await expect(sheet.getByRole("img", { name: "Profile photo of Alex" })).toBeVisible();
  for (const name of ["Yes, looks like them", "No", "Not sure"]) {
    const button = sheet.getByRole("button", { name, exact: true });
    await expect(button).toBeVisible();
    await expect(button.locator("[data-action-icon]")).toHaveCount(1);
  }
  await sheet.getByRole("button", { name: "Learn more" }).click();
  const policy = page.locator('[data-legal="privacy"]');
  await expect(policy).toBeVisible();
  await expect(policy.locator("#private-profile-photo-checks")).toBeVisible();
  await expect(policy.locator("#private-profile-photo-checks")).toHaveAttribute("data-highlight", "");
});

test("an answer thanks you and a failed one can be tried again", async ({ page }) => {
  await page.goto("/dev/preview/PhotoQuestionSheet?chrome=0");
  await page.getByRole("button", { name: "Not sure", exact: true }).click();
  await expect(page.getByText("Thanks! Your answer stays private.")).toBeVisible();
  await page.goto("/dev/preview/PhotoQuestionSheet?chrome=0&variant=failing");
  await page.getByRole("button", { name: "No", exact: true }).click();
  await expect(page.getByText("We couldn’t save your answer. Try again.")).toBeVisible();
  await expect(page.getByRole("button", { name: "No", exact: true })).toBeEnabled();
});
