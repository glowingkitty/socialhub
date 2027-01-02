import { expect, test, type Page } from "@playwright/test";
import { mockPlaces, stored } from "../contact-helpers";

// The refined post box on the Posts page: the draft, the cursor and the page around it.
async function open(page: Page) {
  await page.goto("/?design=refined#posts");
  const box = page.getByRole("form", { name: "Create a post" });
  const field = box.getByRole("textbox", { name: "Your post" });
  await field.click();
  await expect(box).toHaveAttribute("data-expanded", "true");
  return { box, field };
}

test("the cursor is back in the text after every sheet, and the whole text stays", async ({ page }) => {
  const { box, field } = await open(page);
  await field.fill(Array.from({ length: 8 }, (_, i) => `The motorized ballpit, line ${i + 1}`).join("\n"));
  const height = (await field.boundingBox())!.height;
  expect(height).toBeGreaterThan(8 * 20);
  const back = async () => {
    await expect(page.getByRole("dialog")).toHaveCount(0);
    await expect(field).toBeFocused();
    expect((await field.boundingBox())!.height).toBeGreaterThanOrEqual(height - 1);
  };
  await box.getByRole("button", { name: "Close friends" }).click();
  await expect(box.getByRole("button", { name: "Close friends" })).toHaveAttribute("aria-pressed", "true");
  await back();
  await box.getByRole("button", { name: "Add location" }).click();
  await page.getByRole("dialog", { name: "Add a place" }).getByRole("button", { name: "Close" }).click();
  await back();
  await box.getByRole("button", { name: "Add to your post" }).click();
  await page.getByRole("button", { name: "Later" }).click();
  await page.getByRole("dialog", { name: "Post later" }).getByRole("button", { name: "Tomorrow", exact: true }).click();
  await page.getByRole("button", { name: "Set time" }).click();
  await back();
});

test("the × and a press outside close the box and keep the draft", async ({ page }) => {
  const { box, field } = await open(page);
  await field.pressSequentially("A draft that stays");
  await box.getByRole("button", { name: "Close, keep as draft" }).click();
  await expect(box).not.toHaveAttribute("data-expanded", "true");
  await expect(field).not.toBeFocused();
  await expect(field).toHaveValue("A draft that stays");
  await field.click();
  await expect(box).toHaveAttribute("data-expanded", "true");
  await page.locator("#main-content article").first().locator("p").first().click();
  await expect(box).not.toHaveAttribute("data-expanded", "true");
  await expect(field).toHaveValue("A draft that stays");
});

test("press and hold on Post opens Post later; the scheduled post then waits under Upcoming", async ({ page }) => {
  const { box, field } = await open(page);
  await field.fill("Goes out tomorrow");
  const post = box.getByRole("button", { name: "Post", exact: true });
  const at = (await post.boundingBox())!;
  await page.mouse.move(at.x + at.width / 2, at.y + at.height / 2);
  await page.mouse.down();
  const sheet = page.getByRole("dialog", { name: "Post later" });
  await expect(sheet).toBeVisible();
  await page.mouse.up();
  await sheet.getByRole("button", { name: "Tomorrow", exact: true }).click();
  await sheet.getByRole("button", { name: "Set time" }).click();
  await box.getByRole("button", { name: "Schedule", exact: true }).click();
  await expect(field).toHaveValue("");
  await box.getByRole("button", { name: "Add to your post" }).click();
  await page.getByRole("button", { name: "Later" }).click();
  await sheet.getByRole("button", { name: "Tomorrow", exact: true }).click();
  // The waiting post is listed, and the same minute is pointed out without blocking anything.
  await expect(sheet.locator("[data-schedule]")).toContainText("Goes out tomorrow");
  await expect(sheet.locator("[data-collision=same]")).toContainText("Goes out tomorrow");
  await expect(sheet.getByRole("button", { name: "Set time" })).toBeEnabled();
});

test("nothing floats over the text while writing, and the controls come back", async ({ page }) => {
  const { box, field } = await open(page);
  await field.fill(Array.from({ length: 30 }, (_, i) => `line ${i}`).join("\n"));
  const covering = () => field.evaluate((element) => {
    const a = element.getBoundingClientRect();
    return Array.from(document.querySelectorAll<HTMLElement>(".app-header button, .app-header a, .app-shell > button")).filter((item) => {
      const b = item.getBoundingClientRect();
      return getComputedStyle(item).visibility !== "hidden" && b.width > 0 && b.height > 0 && b.left < a.right && b.right > a.left && b.top < a.bottom && b.bottom > a.top;
    }).map((item) => item.getAttribute("aria-label") ?? item.className);
  });
  for (const top of [0, 60, 160]) {
    await box.evaluate((element, y) => {
      let scroller = element.parentElement;
      while (scroller && !(scroller.scrollHeight > scroller.clientHeight + 1 && /auto|scroll/.test(getComputedStyle(scroller).overflowY))) scroller = scroller.parentElement;
      (scroller ?? document.scrollingElement)!.scrollTop = y;
    }, top);
    await expect(field).toBeFocused();
    await expect.poll(covering).toEqual([]);
  }
  await field.fill("");
  await field.blur();
  await expect(page.locator(".app-header .my-profile")).toBeVisible();
});

test("Escape in a sheet closes only that sheet", async ({ page }) => {
  const { box, field } = await open(page);
  await field.fill("Still here");
  await box.getByRole("button", { name: "Add to your post" }).click();
  const sheet = page.getByRole("dialog", { name: "Add to your post" });
  await expect(sheet).toBeVisible();
  await page.keyboard.press("Escape");
  await expect(sheet).toHaveCount(0);
  await expect(box).toHaveAttribute("data-expanded", "true");
  await expect(field).toHaveValue("Still here");
});

test("a post can show only its country: the profile's, a searched place's or a point's on the map", async ({ page }) => {
  await mockPlaces(page);
  const paris = { geometry: { coordinates: [2.3522, 48.8566] }, properties: { name: "Atelier Commun", osm_key: "amenity", osm_value: "arts_centre", city: "Paris", country: "France" } };
  const { box, field } = await open(page);
  const text = "Only the country, please.";
  await field.fill(text);
  const place = page.getByRole("dialog", { name: "Add a place" });
  const line = box.locator("[data-line=place]");
  const choose = async (country: string) => {
    await place.getByRole("button", { name: `Country · ${country}`, exact: true }).click();
    await expect(place).toHaveCount(0);
    await expect(line).toContainText(country);
  };
  const reopen = () => line.locator(".post-box-line-open").click();
  // From the profile, right after the city.
  await box.getByRole("button", { name: "Add location" }).click();
  await expect(place.locator("[data-section=city] + [data-section=country]")).toHaveCount(1);
  await choose("Germany");
  // From a place found by the search.
  await page.route("https://photon.komoot.io/**", (route) => route.fulfill({ json: { features: [paris] } }));
  await reopen();
  await place.getByRole("searchbox").fill("Atelier");
  await place.getByRole("button", { name: /Atelier Commun/ }).click();
  await expect(line).toContainText("Atelier Commun");
  await reopen();
  await choose("France");
  // From a point on the map.
  await box.getByRole("button", { name: /^Remove location/ }).click();
  await box.getByRole("button", { name: "Add location" }).click();
  await expect(place.getByRole("button", { name: "Country · Germany" })).toBeVisible();
  await place.locator(".place-chooser-map-button").click();
  await place.locator(".leaflet-container").click();
  await place.getByRole("button", { name: "Use this point" }).click();
  await expect(line).toBeVisible();
  await reopen();
  await choose("France");
  // The post carries the country and its centre, nothing of the point.
  await box.getByRole("button", { name: "Post", exact: true }).click();
  await expect(page.locator("[data-pinned-post]")).toContainText(text);
  const post = ((await stored(page)).posts as { text: string }[]).find((entry) => entry.text === text)!;
  expect(post).toMatchObject({ location: { precision: "country", label: "France", latitude: 46.2276, longitude: 2.2137 } });
  expect(JSON.stringify(post)).not.toMatch(/Atelier|Paris|48\.8|2\.35/);
});

/** The × was pressed: a small box, the draft in it, and nothing opens it again by itself. */
async function closed(page: Page, box: ReturnType<Page["getByRole"]>, before: number) {
  await expect(box).toHaveAttribute("data-closed", "true");
  await expect(box.getByRole("textbox", { name: "Your post" })).not.toBeFocused();
  await expect(box.getByRole("button", { name: "Close, keep as draft" })).toHaveCount(0);
  await expect.poll(async () => (await box.boundingBox())!.height).toBeLessThan(before);
  await page.waitForTimeout(400);
  await expect(box).toHaveAttribute("data-closed", "true");
}
const press = async (page: Page, button: ReturnType<Page["getByRole"]>) => { if (await page.evaluate(() => navigator.maxTouchPoints > 0)) await button.tap(); else await button.click(); };

test("× closes the box with text in it, with and without the cursor, and a tap on the text opens it", async ({ page }) => {
  const { box, field } = await open(page);
  const text = Array.from({ length: 8 }, (_, i) => `A long draft, line ${i + 1}`).join("\n");
  await field.fill(text);
  await expect(field).toBeFocused();
  const height = (await box.boundingBox())!.height;
  const x = box.getByRole("button", { name: "Close, keep as draft" });
  await press(page, x);
  await closed(page, box, height - 100);
  await expect(field).toHaveValue(text);
  await field.click();
  await expect(box).not.toHaveAttribute("data-closed", "true");
  expect((await field.boundingBox())!.height).toBeGreaterThan(8 * 20);
  // A press outside keeps the text whole; the × is still there and closes it.
  await page.locator("#main-content article").first().locator("p").first().click();
  await expect(field).not.toBeFocused();
  expect((await field.boundingBox())!.height).toBeGreaterThan(8 * 20);
  await press(page, x);
  await closed(page, box, height - 100);
});

test("× closes the box with a picture and a poll; both stay", async ({ page }) => {
  const { box, field } = await open(page);
  await field.fill("With a picture");
  await box.locator("input[data-post-attachment]").setInputFiles("static/pwa/icon-192.png");
  await expect(box.getByRole("list", { name: "Attachments" }).getByRole("listitem")).toHaveCount(1);
  await box.getByRole("button", { name: "Add to your post" }).click();
  await page.getByRole("button", { name: "Poll", exact: true }).click();
  const poll = page.getByRole("dialog", { name: "Ask something" });
  await poll.getByLabel("Question 1").fill("Tea or coffee?");
  await poll.getByLabel("Option 1").fill("Tea");
  await poll.getByLabel("Option 2").fill("Coffee");
  await poll.getByRole("button", { name: "Add poll" }).click();
  await expect(poll).toHaveCount(0);
  const height = (await box.boundingBox())!.height;
  await press(page, box.getByRole("button", { name: "Close, keep as draft" }));
  await closed(page, box, height - 60);
  await expect(box.getByRole("list", { name: "Attachments" })).not.toBeVisible();
  await box.getByRole("button", { name: "Attachments, Poll" }).click();
  await expect(field).toBeFocused();
  await expect(field).toHaveValue("With a picture");
  await expect(box.getByRole("list", { name: "Attachments" }).getByRole("listitem")).toHaveCount(1);
  await expect(box.getByRole("button", { name: "Poll", exact: true })).toBeVisible();
  if (process.env.SHOT) {
    await press(page, box.getByRole("button", { name: "Close, keep as draft" }));
    await page.waitForTimeout(300);
    await page.screenshot({ path: `test-results/x/${test.info().project.name}.png`, scale: "css" });
  }
});
