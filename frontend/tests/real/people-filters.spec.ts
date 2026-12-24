import { expect, test } from "@playwright/test";
import { account, signedIn, signUp } from "./backend";

test("People setup publishes only the public selection and saves the private selection encrypted", async ({ page }) => {
  const calls: { url: string; body: string }[] = [];
  page.on("request", (request) => {
    if (request.method() === "PUT") calls.push({ url: request.url(), body: request.postData() ?? "" });
  });
  const person = account("filters");
  await signUp(page, person);
  await page.goto("/#people");
  await page.getByRole("button", { name: "Search and filter", exact: true }).click();
  const panel = page.getByRole("dialog", { name: "Filter people", exact: true });
  await panel.getByRole("button", { name: "Add your languages first to filter by languages" }).click();
  const setup = page.getByRole("dialog", { name: "Languages", exact: true });
  const languages = setup.getByRole("textbox", { name: "Languages (separate with commas)" });
  await languages.fill("English");
  await setup.getByRole("button", { name: "Private", exact: true }).click();
  await setup.getByRole("button", { name: "Copy from public" }).click();
  await expect(languages).toHaveValue("English");
  await languages.fill("English, Finnish");
  await setup.getByRole("button", { name: "Save", exact: true }).click();
  await expect(setup).not.toBeVisible({ timeout: 30_000 });
  await expect(panel.getByRole("combobox", { name: "Languages", exact: true })).toBeVisible();

  const published = calls.find(({ url }) => url.endsWith("/me/public-profile"));
  expect(JSON.parse(published?.body ?? "{}").filter_profile.languages).toEqual(["English"]);
  expect(calls.some(({ url }) => url.endsWith("/profile/private"))).toBe(true);
  expect(calls.every(({ body }) => !body.includes("Finnish"))).toBe(true);

  await page.reload();
  // The app starts on the signed-out page and rebuilds it once the account is open, which
  // closes a filter panel opened before that.
  await signedIn(page, person);
  await page.getByRole("button", { name: "Search and filter", exact: true }).click();
  const group = panel.getByRole("group", { name: "Languages", exact: true });
  await group.getByRole("button", { name: "Edit profile details" }).click();
  await expect(languages).toHaveValue("English");
  await setup.getByRole("button", { name: "Private", exact: true }).click();
  await expect(languages).toHaveValue("English, Finnish");
});

test("the setup window waits for the stored details, so an early save can't replace them", async ({ page }) => {
  const person = account("filterwait");
  await signUp(page, person);
  await page.goto("/#people");
  const panel = page.getByRole("dialog", { name: "Filter people", exact: true });
  const setup = page.getByRole("dialog", { name: "Languages", exact: true });
  const languages = setup.getByRole("textbox", { name: "Languages (separate with commas)" });
  const save = setup.getByRole("button", { name: "Save", exact: true });
  await page.getByRole("button", { name: "Search and filter", exact: true }).click();
  await panel.getByRole("button", { name: "Add your languages first to filter by languages" }).click();
  await languages.fill("English");
  await save.click();
  await expect(setup).not.toBeVisible({ timeout: 30_000 });

  // The public details take their time after the reload; the window opens before they are here.
  let release = () => {};
  const held = new Promise<void>((resolve) => { release = resolve; });
  await page.context().route(/\/me\/public-profile$/, async (route) => {
    if (route.request().method() === "GET") await held;
    await route.continue();
  });
  await page.reload();
  await signedIn(page, person);
  await page.getByRole("button", { name: "Search and filter", exact: true }).click();
  await panel.getByRole("button", { name: "Add your languages first to filter by languages" }).click();
  await expect(languages).toBeDisabled();
  await expect(save).toBeDisabled();
  await expect(setup.getByRole("status")).toHaveText("Loading…");
  release();
  await expect(languages).toBeEnabled({ timeout: 30_000 });
  await expect(languages).toHaveValue("English");
  await expect(save).toBeEnabled();
});
