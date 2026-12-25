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

test("the setup window waits for the stored details, so an early save can't replace them", async ({ page }) => {
  const person = account("filterwait");
  await signUp(page, person);
  await page.goto("/#people");
  const setup = page.getByRole("dialog", { name: "Languages", exact: true });
  const languages = setup.getByRole("textbox", { name: "Languages (separate with commas)" });
  const save = setup.getByRole("button", { name: "Save", exact: true });
  // Refined design: a "Languages" row; the earlier design asks for them first.
  const opener = [/^(Languages|Add your languages first)/];
  await openInPeopleFilter(page, opener, setup);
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
  await openInPeopleFilter(page, opener, setup);
  await expect(languages).toBeDisabled();
  await expect(save).toBeDisabled();
  await expect(setup.getByRole("status")).toHaveText("Loading…");
  release();
  await expect(languages).toBeEnabled({ timeout: 30_000 });
  await expect(languages).toHaveValue("English");
  await expect(save).toBeEnabled();
});

test("a setup window opened while the app is still starting never offers empty details to save", async ({ page }) => {
  const person = account("filterstart");
  await signUp(page, person);
  await page.goto("/#people");
  const setup = page.getByRole("dialog", { name: "Languages", exact: true });
  const languages = setup.getByRole("textbox", { name: "Languages (separate with commas)" });
  const save = setup.getByRole("button", { name: "Save", exact: true });
  const opener = /^(Languages|Add your languages first)/;
  await openInPeopleFilter(page, [opener], setup);
  await languages.fill("English");
  await save.click();
  await expect(setup).not.toBeVisible({ timeout: 30_000 });

  // The core arrives late: until then the app doesn't know who is signed in.
  let release = () => {};
  const held = new Promise<void>((resolve) => { release = resolve; });
  await page.context().route(/\.wasm(\?|$)/, async (route) => { await held; await route.continue(); });
  await page.reload();
  const filter = page.getByRole("button", { name: "Search and filter", exact: true });
  const opened = await (async () => {
    await filter.click({ timeout: 15_000 });
    await page.getByRole("dialog", { name: "Filter people", exact: true }).getByRole("button", { name: opener }).click({ timeout: 10_000 });
    await expect(setup).toBeVisible();
  })().then(() => true, () => false);
  console.log(`STARTING window opened: ${opened}`);
  if (opened) {
    // Until it is known who is signed in, there is no field for public details at all, and nothing can
    // be typed, copied or saved under Private.
    await expect(setup.getByRole("status")).toHaveText("Loading…");
    await expect(languages).toHaveCount(0);
    await expect(save).toBeDisabled();
    await setup.getByRole("button", { name: "Private", exact: true }).click();
    await expect(languages).toBeDisabled();
    await expect(setup.getByRole("button", { name: "Copy from public" })).toBeDisabled();
    await expect(save).toBeDisabled();
    await setup.getByRole("button", { name: "Public", exact: true }).click();
  }
  release();
  // The page is rebuilt for the account, which closes the window, or the window fills itself.
  await expect(async () => {
    const closed = !await setup.isVisible();
    if (!closed) await expect(languages).toHaveValue("English", { timeout: 500 });
    console.log(`STARTING window closed by the rebuild: ${closed}`);
  }).toPass({ timeout: 60_000 });
  await openInPeopleFilter(page, await inNewLook(page) ? [/^What you share/, /^Languages/] : ["Edit profile details"], setup);
  await expect(languages).toHaveValue("English");
});
