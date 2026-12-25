import { expect, test, type Locator, type Page } from "@playwright/test";

// Saving interests replaces the whole stored list. Opened before the own details have arrived, these
// windows looked empty, and saving from there deleted what was stored.
const stored = { interests: ["climbing"], privateInterests: ["ceramics"], languages: ["English"], privateLanguages: ["Finnish"] };
async function openEarly(page: Page, preview: string, variant = "") {
  await page.addInitScript((value) => { (window as unknown as Record<string, unknown>).__socialhubLateDetails = { stored: value }; }, stored);
  await page.goto(`/dev/preview/${preview}?chrome=0${variant ? `&variant=${variant}` : ""}`);
}
const kept = (page: Page) => page.evaluate(() => {
  const { interests, privateInterests } = (window as unknown as { __socialhubLateDetails: { stored: typeof stored } }).__socialhubLateDetails.stored;
  return { interests, privateInterests };
});
const tell = (page: Page, event: string) => page.evaluate((name) => { document.dispatchEvent(new Event(name)); }, event);
/** A click that gets through only when the button takes it. */
const pressAnyway = (button: Locator) => button.evaluate((node: HTMLButtonElement) => node.click());

for (const { name, preview, save } of [
  { name: "People filter window", preview: "PeopleFilterSetup", save: "Save" },
  { name: "interests in the profile", preview: "InterestsEditor", save: "Save interests" },
]) {
  test(`${name}: saving before the own interests are here deletes none of them`, async ({ page }) => {
    await openEarly(page, preview);
    const button = page.getByRole("button", { name: save, exact: true });
    await expect(button).toBeVisible();
    await pressAnyway(button);
    await page.waitForTimeout(500);
    expect(await kept(page)).toEqual({ interests: ["climbing"], privateInterests: ["ceramics"] });
  });

  test(`${name}: the own interests appear when they arrive, and a new one is added to them`, async ({ page }) => {
    await openEarly(page, preview);
    const button = page.getByRole("button", { name: save, exact: true });
    const search = page.getByRole("searchbox", { name: "Search interests" });
    await expect(button).toBeDisabled();
    await expect(search).toBeDisabled();
    await tell(page, "own-details-arrive");
    await expect(page.getByRole("button", { name: "Remove Climbing", exact: true })).toBeVisible();
    await search.fill("LGBTQ+");
    await page.getByRole("button", { name: "LGBTQ+", exact: true }).click();
    await button.click();
    await expect.poll(async () => (await kept(page)).interests.length + (await kept(page)).privateInterests.length).toBe(3);
    const after = await kept(page);
    expect(after.interests).toContain("climbing");
    expect(after.privateInterests).toContain("ceramics");
  });

  test(`${name}: when the own interests can't be read, nothing can be saved`, async ({ page }) => {
    await openEarly(page, preview);
    const button = page.getByRole("button", { name: save, exact: true });
    await expect(button).toBeVisible();
    await tell(page, "own-details-fail");
    await expect(page.getByRole("alert")).toBeVisible();
    await expect(button).toBeDisabled();
    await expect(page.getByRole("searchbox", { name: "Search interests" })).toBeDisabled();
  });
}

test("People filter window: languages can't be typed before they are here, and then show both lists", async ({ page }) => {
  await openEarly(page, "PeopleFilterSetup", "languages");
  const languages = page.getByRole("textbox", { name: "Languages (separate with commas)" });
  await expect(languages).toBeDisabled();
  await page.getByRole("button", { name: "Private", exact: true }).click();
  await expect(languages).toBeDisabled();
  await tell(page, "own-details-arrive");
  await expect(languages).toHaveValue("Finnish");
  await languages.fill("Finnish, Danish");
  await page.getByRole("button", { name: "Public", exact: true }).click();
  await expect(languages).toHaveValue("English");
  await page.getByRole("button", { name: "Private", exact: true }).click();
  await expect(languages).toHaveValue("Finnish, Danish");
});
