import { expect, test } from "@playwright/test";
import { healthy } from "../helpers";
import { openRefined } from "../refined";

// The person page of the refined design: PhPerson, PopPhRel4, PopPhMet4, S4PhPlace, S4PhSearch, S4PhInvite.
const actions = (page: import("@playwright/test").Page) => page.evaluate(() => { (window as any).said = []; document.addEventListener("preview-action", (event) => (window as any).said.push((event as CustomEvent).detail)); });
const said = (page: import("@playwright/test").Page) => page.evaluate(() => (window as any).said as string[]);

test("the header: big portrait, where you met, call, message and how you know each other", async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await openRefined(page, "pages/ProfilePage", "originAbout");
  const portrait = (await page.locator(".profile-header .portrait").boundingBox())!;
  expect(portrait.width).toBeCloseTo(156, 0);
  await expect(page.locator(".met-card")).toContainText("Neighbourhood Garden");
  await expect(page.locator(".refined-actions .main-button")).toHaveText("Message");
  await expect(page.getByRole("button", { name: "Close friend. Change how you know each other" })).toBeVisible();
  const tabs = page.getByRole("tab");
  await expect(tabs).toHaveText(["Posts", "About me", "Both met", "Events", "Projects"]);
  await expect(page.locator(".refined-about")).toContainText("Interests");
  await expect(page.locator(".refined-about")).toContainText("Description");
  await healthy(page);
});

test("how do you know: one tap changes it, remove and report stay in reach", async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await openRefined(page, "pages/ProfilePage", "originAbout");
  const know = page.locator(".relation-button");
  await know.click();
  const sheet = page.getByRole("dialog", { name: "How do you know Lena?" });
  await expect(sheet.getByRole("radio", { name: "Close friend" })).toBeChecked();
  await expect(sheet.getByRole("button", { name: "Remove", exact: true })).toBeVisible();
  await expect(sheet.getByRole("button", { name: "Report", exact: true })).toBeVisible();
  await sheet.getByRole("radio", { name: "Met" }).click();
  await expect(sheet).toHaveCount(0);
  await expect(know).toHaveAttribute("data-relation", "met");
  await know.click();
  await sheet.getByRole("button", { name: "Remove", exact: true }).click();
  await expect(page.getByRole("dialog", { name: "Remove your connection with Lena?" })).toBeVisible();
});

test("ways to reach: four in sight, the rest behind the last button", async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await openRefined(page, "pages/ProfilePage", "contactReach");
  const toggle = page.locator(".reach-toggle button");
  await expect(page.locator("[data-entry]")).toHaveCount(4);
  await expect(page.locator(".suggest-tile")).toHaveCount(0);
  await toggle.click();
  await expect(toggle).toHaveAttribute("aria-expanded", "true");
  expect(await page.locator(".suggest-tile").count()).toBeGreaterThan(0);
  await toggle.click();
  await expect(page.locator(".suggest-tile")).toHaveCount(0);
});

test("where you met: a place is saved with its month only on Save", async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await openRefined(page, "MetSheet", "cafe");
  await actions(page);
  const sheet = page.getByRole("dialog", { name: "Café Lume" });
  await expect(sheet).toContainText("Where you met Lena · Reichenberger Straße 80");
  await expect(sheet.getByRole("button", { name: "June 2025" })).toBeVisible();
  const tiles = sheet.locator(".met-sheet-tiles button");
  await expect(tiles.first()).toHaveAttribute("aria-pressed", "true");
  const other = (await tiles.nth(1).innerText()).trim();
  await tiles.nth(1).click();
  await expect(page.locator(".met-sheet h2")).toHaveText(other);
  expect(await said(page)).toEqual([]);
  await page.getByRole("button", { name: "Save" }).click();
  await expect.poll(() => said(page)).toHaveLength(2);
  const [saved] = await said(page);
  expect(JSON.parse(saved.slice(5))).toMatchObject({ name: other, date: "2025-06" });
});

test("where you met: the search opens the place picker", async ({ page }) => {
  await openRefined(page, "MetSheet");
  await page.getByRole("button", { name: "Search a place or event" }).click();
  await expect(page.locator(".place-chooser[data-purpose=met]")).toBeVisible();
});

test("a changed place shows on the person and stays after a reload", async ({ page }) => {
  await page.route("https://tile.openstreetmap.org/**", (route) => route.fulfill({ status: 204 }));
  await page.setViewportSize({ width: 390, height: 844 });
  await page.goto("/people?panel=profile:lena&design=refined");
  await page.getByRole("button", { name: "Change where you met" }).click();
  const tile = page.locator(".met-sheet-tiles button").nth(1);
  const name = (await tile.innerText()).trim();
  await tile.click();
  await page.locator(".met-sheet").getByRole("button", { name: "Save" }).click();
  await expect(page.locator(".met-sheet")).toHaveCount(0);
  await expect(page.locator(".met-card")).toContainText(name);
  await page.reload();
  await expect(page.locator(".met-card")).toContainText(name);
});

test("invite people: choose, invite, or open the link", async ({ page }) => {
  await openRefined(page, "GroupInviteSheet");
  await actions(page);
  const main = page.locator(".group-invite-sheet .main-button");
  await expect(main).toBeDisabled();
  await page.locator(".invite-rows button").nth(0).click();
  await page.getByRole("searchbox", { name: "Search a name" }).fill("lena");
  await expect(page.locator(".invite-rows button")).toHaveCount(1);
  await page.locator(".invite-rows button").click();
  await expect(main).toHaveText("Invite 2");
  await main.click();
  await expect.poll(() => said(page)).toEqual(["add:2", "done"]);
  await page.getByRole("button", { name: "Invite via link" }).click();
  await expect.poll(() => said(page)).toContain("link");
});

test("your own profile: my code, Edit and Share under the name", async ({ page }) => {
  await page.setViewportSize({ width: 390, height: 844 });
  await openRefined(page, "pages/ProfilePage", "own");
  const row = page.locator(".refined-actions");
  await expect(row.getByRole("button")).toHaveCount(3);
  await expect(row.getByRole("button", { name: "My code" })).toBeVisible();
  await expect(row.getByRole("button", { name: "Share" })).toBeVisible();
  await row.getByRole("button", { name: "Edit" }).click();
  await expect(page.getByRole("tab", { name: "About me" })).toHaveAttribute("aria-selected", "true");
  await healthy(page);
});

test("About me keeps the short line about someone beside their longer text", async ({ page }) => {
  await page.goto("/people?person=christopher&design=refined&theme=dark");
  const pane = page.locator(".context-pane");
  await pane.getByRole("tab", { name: "About me" }).click();
  await expect(pane.getByText("Code, crafts & good company.")).toBeVisible();
  await expect(pane.locator(".refined-about .about-text")).toHaveCount(2);
});
