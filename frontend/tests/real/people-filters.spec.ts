import { expect, test } from "@playwright/test";
import { inNewLook } from "../refined";
import { account, openInPeopleFilter, signUp } from "./backend";

test("People setup publishes only the public selection and saves the private selection encrypted", async ({ page }) => {
  const calls: { url: string; body: string }[] = [];
  page.on("request", (request) => {
    if (request.method() === "PUT") calls.push({ url: request.url(), body: request.postData() ?? "" });
  });
  const person = account("filters");
  await signUp(page, person);
  await page.goto("/#people");
  const panel = page.getByRole("dialog", { name: "Filter people", exact: true });
  // A button in the earlier design, the filter's own row in the refined one.
  const refined = await inNewLook(page);
  const setup = page.getByRole("dialog", { name: "Languages", exact: true });
  await openInPeopleFilter(page, [refined ? /^Languages/ : "Add your languages first to filter by languages"], setup);
  const languages = setup.getByRole("textbox", { name: "Languages (separate with commas)" });
  await languages.fill("English");
  await setup.getByRole("button", { name: "Private", exact: true }).click();
  await setup.getByRole("button", { name: "Copy from public" }).click();
  await expect(languages).toHaveValue("English");
  await languages.fill("English, Finnish");
  await setup.getByRole("button", { name: "Save", exact: true }).click();
  await expect(setup).not.toBeVisible({ timeout: 30_000 });
  await expect(refined ? panel.getByRole("button", { name: /^Languages/ }) : panel.getByRole("combobox", { name: "Languages", exact: true })).toBeVisible();

  const published = calls.find(({ url }) => url.endsWith("/me/public-profile"));
  expect(JSON.parse(published?.body ?? "{}").filter_profile.languages).toEqual(["English"]);
  expect(calls.some(({ url }) => url.endsWith("/profile/private"))).toBe(true);
  expect(calls.every(({ body }) => !body.includes("Finnish"))).toBe(true);

  await page.reload();
  if (refined) {
    // "What you share" is a page inside the filter; only that page has a "Birth year" row.
    await openInPeopleFilter(page, [/^What you share/], panel.getByRole("button", { name: "Birth year", exact: true }));
    await panel.getByRole("button", { name: /^Languages/ }).click();
    await expect(setup).toBeVisible();
  } else await openInPeopleFilter(page, ["Edit profile details"], setup);
  await expect(languages).toHaveValue("English");
  await setup.getByRole("button", { name: "Private", exact: true }).click();
  await expect(languages).toHaveValue("English, Finnish");
});
